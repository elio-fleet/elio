# Collects inventory categories of a server in a single SSH session and
# records them (Inventory::Snapshot), along with the server's root access and
# SSH status. Each category is isolated: a failing collector, a timeout or a
# parsing bug only marks its own category as failed. Activities for what
# changed are logged from the second collection on (never on the first one).
#
# Never raises; returns { category => Inventory::Collector::Outcome }.
class Inventory::Collection
  def self.call(server, categories: Inventory::Collector.categories, **connection_options)
    new(server, categories.map(&:to_s), connection_options).call
  end

  def initialize(server, categories, connection_options)
    @server = server
    @categories = categories
    @connection_options = connection_options
  end

  def call
    outcomes = {}
    privilege = nil
    packages_before = package_database

    Ssh::Connection.open(@server, **@connection_options) do |ssh|
      privilege = ssh.privilege
      @categories.each { |category| outcomes[category] = collect(category, ssh) }
    end

    record(outcomes, privilege)
    @server.refresh_health!
    refresh_packages(packages_before)
    Vulnerabilities.cover(@server) if outcomes.values_at("os", "docker").compact.any? { |outcome| outcome.status.in?(%w[ok partial]) }
    outcomes
  rescue Ssh::Connection::Error => e
    @server.record_ssh_status!(false) if e.reason == :key_refused
    @server.record_host_key_mismatch!(e.new_fingerprint, key_type: e.new_type, new_algorithm: e.new_algorithm?) if e.is_a?(Ssh::Connection::HostKeyMismatchError)
    failed = @categories.index_with { error_outcome("#{e.title} — #{e.message}") }
    failed.each { |category, outcome| save_snapshot(category, outcome, privileged: false) }
    @server.refresh_health!
    failed
  end

  private

  def collect(category, ssh)
    snapshot = @server.inventory(category)
    Inventory::Collector.for(category).new(ssh, previous: (snapshot.data if snapshot&.collected?)).collect
  rescue Ssh::Connection::CommandTimeoutError, Inventory::Collector::Error => e
    error_outcome(e.message)
  rescue Ssh::Connection::Error => e
    error_outcome("#{e.title} — #{e.message}")
  rescue StandardError => e
    Rails.error.report(e, context: { server_id: @server.id, category: category })
    error_outcome(I18n.t("inventory.collection.internal_error", class: e.class))
  end

  def record(outcomes, privilege)
    now = Time.current
    @server.update_columns(privilege: privilege.to_s, inventoried_at: now)
    @server.record_ssh_status!(true)
    outcomes.each { |category, outcome| save_snapshot(category, outcome, privileged: privilege != :none, now: now) }
  end

  def save_snapshot(category, outcome, privileged:, now: Time.current)
    snapshot = @server.inventory_snapshots.find_or_initialize_by(category: category)
    previous = snapshot.collected? ? snapshot.data : nil

    if outcome.status == "error"
      snapshot.update!(status: "error", message: outcome.message, checked_at: now)
      @server.inventory_snapshots.reset
    else
      collector = Inventory::Collector.for(category)
      data = outcome.data.as_json
      kept = collector.snapshot_data(data)
      snapshot.update!(status: outcome.status, message: outcome.message, data: kept, privileged: privileged, collected_at: now, checked_at: now)
      log_changes(collector, previous, kept) if previous
      attributes = collector.server_attributes(data)
      addresses = @server.ip_addresses
      @server.update_columns(attributes) if attributes.any?
      Integrations::ReattachJob.schedule if addresses.sort != @server.ip_addresses.sort
      # What follows (the next categories' records, the health) reads the new
      # snapshot, not the copy loaded before the collection.
      @server.inventory_snapshots.reset
      collector.record(@server, data, now)
    end
  end

  # When dpkg last changed something on the server, read with its health
  # (the first part of the "stamp" of the pending updates).
  def package_database = @server.inventory("health")&.data&.dig("updates_stamp").to_s.split(".").first

  # Packages were installed or upgraded since the last health check: their
  # inventory (and so the vulnerabilities) now, rather than at its next run
  # in a few hours.
  def refresh_packages(before)
    after = package_database
    return if before.nil? || after.nil? || before == after || @categories.include?("packages")
    return unless @server.inventory("packages")&.collected?

    Inventory::CollectJob.perform_later(@server, %w[packages])
  end

  def log_changes(collector, previous, data)
    collector.changes(previous, data).each do |change|
      details = change.fetch(:data, {})
      details = details.merge(was_required: reboot_was_required?(details[:previous_boot_at])).compact if change.fetch(:kind) == :server_rebooted
      Activity.record!(change.fetch(:kind), server: @server, user: nil, **details)
    end
  end

  # Whether the server asked for a reboot since its previous boot (only a
  # reboot lifts it); nil when its health was never read.
  def reboot_was_required?(previous_boot_at)
    health = @server.inventory("health")
    return unless health&.collected?

    required_at = health.data["reboot_last_required_at"]
    required_at.present? && Time.iso8601(required_at) > Time.iso8601(previous_boot_at)
  end

  def error_outcome(message) = Inventory::Collector::Outcome.new(status: "error", data: {}, message: message)
end
