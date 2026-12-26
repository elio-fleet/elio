require "resolv"

class Server < ApplicationRecord
  include HealthThresholdOverrides

  # Activities logged when the health of the server or the state of its Docker changes.
  HEALTH_KINDS = { "ok" => :health_recovered, "warn" => :health_warning, "crit" => :health_critical }.freeze
  DOCKER_KINDS = { "ok" => :docker_recovered, "warn" => :docker_warning, "crit" => :docker_critical }.freeze

  has_many :account_snapshots, dependent: :delete_all
  has_many :temporary_accesses, dependent: :delete_all
  has_many :activities, dependent: :nullify
  has_many :server_group_memberships, dependent: :delete_all
  has_many :server_groups, -> { order(:name) }, through: :server_group_memberships
  has_many :inventory_snapshots, class_name: "Inventory::Snapshot", dependent: :delete_all
  has_many :health_samples, class_name: "Inventory::HealthSample", dependent: :delete_all
  has_many :reachability_hours, dependent: :delete_all
  has_many :packages, class_name: "Inventory::Package", dependent: :delete_all
  has_many :server_vulnerabilities, dependent: :delete_all
  has_many :notes, class_name: "ServerNote", dependent: :delete_all
  has_many :dns_records, dependent: :nullify
  has_many :muted_problems, dependent: :delete_all
  # Tasks keep the server's name; a server deleted while waiting fails its items.
  has_many :background_task_items, dependent: :nullify
  has_many :uptime_kuma_monitors, -> { by_name }, dependent: :nullify
  has_many :ovh_resources, dependent: :nullify
  has_many :coolify_resources, dependent: :nullify
  before_destroy(prepend: true) { BackgroundTaskItem.cancel_for_server!(self) }

  HEALTH_STATES = %w[ok warn crit unknown].freeze

  # How root commands run on the server (see Ssh::Connection#privilege), as
  # found by the last inventory: root, sudo or none.
  PRIVILEGES = %w[root sudo none].freeze
  validates :privilege, inclusion: { in: PRIVILEGES }, allow_nil: true

  scope :in_group, ->(group) { where(id: ServerGroupMembership.where(server_group: group).select(:server_id)) }
  HOSTNAME_REGEXP = /\A(?=.{1,253}\z)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*\z/i

  normalizes :name, :host, :username, with: ->(value) { value.strip }
  normalizes :expected_ports, with: ->(value) { value.squish.presence }
  normalizes :expected_containers, with: ->(value) { value.split(/[\s,]+/).compact_blank.uniq.join(", ").presence }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :host, presence: true
  # The same account on the same machine once (unique index on lower(host), port, username).
  validates :host, uniqueness: { scope: %i[port username], case_sensitive: false, message: :address_taken }, if: -> { host.present? }
  validates :port, numericality: { only_integer: true, in: 1..65_535 }
  # A POSIX account name (useradd's default rule), never passed to a shell anyway.
  USERNAME_FORMAT = /\A[a-z_][a-z0-9_.-]{0,31}\z/i
  validates :username, presence: true, format: { with: USERNAME_FORMAT, allow_blank: true }
  validate :host_must_be_an_ip_or_hostname
  validate :extra_addresses_must_be_ips
  validate :expected_ports_must_be_valid
  # Docker's rule for a container name (the slash it prints first removed).
  CONTAINER_NAME = /\A[a-z0-9][a-z0-9_.-]*\z/i
  validates :expected_containers, length: { maximum: 1000 }
  validate :expected_containers_must_be_names

  # Matching with external resources (probes, provider IPs): every address
  # by which the server is known.
  scope :with_address, ->(address) { where("servers.ip_addresses @> ?::jsonb OR servers.extra_addresses @> ?::jsonb OR servers.host = ?", [ address ].to_json, [ address ].to_json, address) }

  before_update :reset_reachability, if: -> { will_save_change_to_host? || will_save_change_to_port? }

  # Remembers whether the app could log in over SSH (see Ssh::Check); `nil` = unknown.
  # Logs ssh_access_lost when a server that accepted the Elio key refuses it.
  def record_ssh_status!(ok)
    lost = ssh_ok == true && ok == false
    changed = ssh_ok != ok
    update_columns(ssh_ok: ok, ssh_checked_at: Time.current)
    Activity.record!(:ssh_access_lost, server: self) if lost
    refresh_health! if changed && health_status.present?
  end

  # The last host key it presented was refused and is not accepted yet.
  def host_key_mismatch? = last_host_key_event&.kind == "host_key_mismatch"

  def last_host_key_event = activities.where(kind: %w[host_key_mismatch host_key_changed]).order(:id).last

  # Logs host_key_mismatch the first time the server presents a fingerprint
  # Elio does not know (once per new fingerprint, until it is accepted), with
  # the key type and whether it is a new algorithm rather than a changed key.
  def record_host_key_mismatch!(new_fingerprint, key_type: nil, new_algorithm: false)
    return if host_key_mismatch? && last_host_key_event.data["new_fingerprint"] == new_fingerprint

    Activity.record!(:host_key_mismatch, server: self, new_fingerprint: new_fingerprint, key_type: key_type, new_algorithm: new_algorithm)
  end

  # Failed pings in a row before a server is declared down: one lost
  # connection (network blip, sshd restarting) is not an event.
  UNREACHABLE_AFTER = 2

  # Remembers a ping result (see Servers::Ping) and logs when the server goes
  # down (server_unreachable, after UNREACHABLE_AFTER failures in a row) or
  # comes back (server_back_online). A server never seen answering (just
  # added with a wrong port, address changed) cannot go down: no event.
  def record_reachability!(reachable)
    now = Time.current
    if reachable
      back = unreachable_declared?
      update_columns(reachable: true, last_checked_at: now, last_reachable_at: now, ping_failures: 0)
      Activity.record!(:server_back_online, server: self) if back
    else
      update_columns(reachable: false, last_checked_at: now, ping_failures: ping_failures + 1)
      Activity.record!(:server_unreachable, server: self) if ping_failures == UNREACHABLE_AFTER && last_reachable_at
    end
  end

  # The server was seen answering, then failed enough pings in a row to be
  # declared down (server_unreachable logged).
  def unreachable_declared? = ping_failures >= UNREACHABLE_AFTER && last_reachable_at.present?

  # How long the server page trusts a port or SSH result instead of checking
  # again on display (one SSH login per visit otherwise).
  FRESH_CHECK = 5.minutes

  # The last ping is recent enough to be shown as is.
  def reachability_fresh? = !reachable.nil? && last_checked_at.present? && last_checked_at > FRESH_CHECK.ago

  # Elio logged in recently (check, inventory, key scan). A failure is always
  # checked again: its details (host key, setup hint) are not stored.
  def ssh_fresh? = ssh_ok == true && ssh_checked_at.present? && ssh_checked_at > FRESH_CHECK.ago

  def inventory(category) = inventory_snapshots.find { |snapshot| snapshot.category == category.to_s }

  # Categories collected only in part, grouped by their reason so that a cause
  # shared by several (no access to Docker) is told once:
  # { reason => [category, …] }, categories in collection order.
  def partial_collections
    order = Inventory::Collector.categories
    inventory_snapshots.select { |snapshot| snapshot.status == "partial" }
                       .sort_by { |snapshot| order.index(snapshot.category) || order.size }
                       .group_by(&:message).transform_values { |snapshots| snapshots.map(&:category) }
  end

  # Host name of the machine (os inventory), nil until collected.
  def hostname = inventory(:os)&.data&.dig("hostname")

  # Shown next to the name when it says something more (not the same name).
  def distinct_hostname
    hostname if hostname.present? && hostname.split(".").first.casecmp?(name.parameterize) == false && !hostname.casecmp?(name)
  end

  # The addresses allowed to reach its SSH port (SshSource): those chosen by
  # its groups (a group without a choice does not restrict), the whole list
  # when no group chose. Empty list = SSH open to everyone.
  def ssh_sources
    chosen = server_groups.flat_map(&:ssh_source_ids).uniq
    chosen.any? ? SshSource.where(id: chosen).ordered.to_a : SshSource.ordered.to_a
  end

  # What the suggested firewall rules do with the incoming IPv6: whether they
  # block it, and the ports they keep open in it. A group that needs IPv6
  # passes before one that blocks it; without a choice, the settings.
  Ipv6Policy = Data.define(:blocked, :ports)

  def ufw_ipv6_policy
    choices = server_groups.group_by(&:ufw_ipv6)
    return Ipv6Policy.new(blocked: false, ports: []) if choices.key?("open")
    return Ipv6Policy.new(blocked: true, ports: choices["blocked"].map(&:ufw_ipv6_port_list)) if choices.key?("blocked")

    Ipv6Policy.new(blocked: AppSetting.current.ufw_block_ipv6, ports: [ AppSetting.current.ufw_ipv6_port_list ])
  end

  # The groups whose choice restricts its SSH sources (for the explanation).
  def ssh_source_groups = server_groups.select { |group| group.ssh_source_ids.any? }

  # Every address of the server: collected by the network inventory, added by
  # hand, and the SSH host when it is an IP. Public addresses first.
  def addresses
    ([ host ].select { |value| Inventory::IpScope.ip?(value) } + ip_addresses + extra_addresses).uniq
  end

  # Search of the fleet page: name, SSH host, host name or any address (part of it).
  def matches_search?(query)
    words = query.to_s.downcase.split
    haystack = [ name, host, hostname, *addresses, *dns_names ].compact.join(" ").downcase
    words.all? { |word| haystack.include?(word) }
  end

  # The DNS names that point to the server (every DNS source).
  def dns_names = dns_records.map(&:name).uniq

  # { address => other servers that have it too }, for the addresses read on
  # the server or added by hand: a conflict on one network, a shared (virtual)
  # address, or simply two private networks numbered alike.
  def servers_sharing_addresses
    addresses = (ip_addresses + extra_addresses).uniq
    return {} if addresses.empty?

    others = Server.where.not(id: id).where("servers.ip_addresses ?| array[:addresses] OR servers.extra_addresses ?| array[:addresses]", addresses: addresses).order(:name).to_a
    addresses.index_with { |address| others.select { |other| (other.ip_addresses + other.extra_addresses).include?(address) } }.compact_blank
  end

  # Text field of the form: "203.0.113.4, 2001:db8::1".
  def extra_addresses_text = extra_addresses.join(", ")

  def extra_addresses_text=(text)
    self.extra_addresses = text.to_s.split(/[\s,;]+/).map(&:strip).compact_blank.uniq
  end

  # Ports this server may expose publicly, on top of those of its groups
  # (Inventory::PortAnalysis); nil = nothing of its own.
  # Containers that must run on this server (Inventory::DockerStatus), by name.
  def expected_container_names = expected_containers.to_s.split(", ")

  def expected_port_list = expected_ports.present? ? Inventory::PortList.new(expected_ports) : nil

  # "Ignore" an unexpected port: adds "8081/tcp" to its own expected ports.
  # False when the port was already there.
  def add_expected_port!(port, proto)
    return false if expected_port_list&.include?(port, proto)

    update!(expected_ports: [ expected_ports, "#{port.to_i}/#{proto}" ].compact_blank.join(", "))
  end

  # Health shown in the interface: "off" when the last ping failed, otherwise
  # the state computed from the inventory (ok, warn, crit, unknown).
  def health_state = reachable == false ? "off" : (health_status || "unknown")

  # Main reasons of the health state, most serious first.
  def health_reason_texts = Array(health_reasons).map { |reason| Inventory::HealthStatus.text(reason) }

  # Reasons of the Docker state (docker_status, Inventory::DockerStatus: ok,
  # warn, crit, or nil without a readable Docker), most serious first.
  def docker_reason_texts = Array(docker_reasons).map { |reason| Inventory::HealthStatus.text(reason) }

  # Recomputes the health of the server (Inventory::HealthStatus) and the state
  # of its Docker (Inventory::DockerStatus), and logs each change between ok,
  # warn and crit (not on the first evaluation), or a new reason while the
  # state stays warn or crit (`new_reasons: false` after an upgrade, when the
  # rules rename reasons that are not new problems; `log: false` when a problem
  # is set aside or taken back: nothing changed on the server).
  def refresh_health!(new_reasons: true, log: true)
    previous = { health: health_status, docker: docker_status, health_reasons: health_reasons, docker_reasons: docker_reasons }
    inventory_snapshots.reset
    health = Inventory::HealthStatus.evaluate(self)
    docker = Inventory::DockerStatus.evaluate(self)
    update_columns(health_status: health.state, health_reasons: health.reasons.map(&:to_h),
                   docker_status: docker.state, docker_reasons: docker.reasons.map(&:to_h))
    return unless log

    record_state_change(previous[:health], (previous[:health_reasons] if new_reasons), health, HEALTH_KINDS)
    record_state_change(previous[:docker], (previous[:docker_reasons] if new_reasons), docker, DOCKER_KINDS)
  end

  # The same after a change of the rules (a threshold, an alert) that may move
  # many servers at once: each keeps its events, notified together, one
  # message per kind, instead of one per server.
  def self.refresh_health_together!(servers = all, **options)
    Current.set(events_together: true) { servers.find_each { |server| server.refresh_health!(**options) } }
  end

  # Translation keys of the reasons raised by the extensions (Integration.health_reasons).
  EXTENSION_REASON_PREFIXES = %w[integrations. dns.health.].freeze

  # After an extension sync: only the reasons of the extensions can have
  # changed, so the whole health (inventory, vulnerabilities…) is computed
  # again only for the servers whose extension reasons differ from the
  # stored ones, not for the whole fleet.
  def self.refresh_extension_health!(servers)
    servers.each { |server| server.refresh_health! if server.extension_reasons_changed? }
  end

  def extension_reasons_changed?
    stored = Array(health_reasons).select { |reason| reason["key"].to_s.start_with?(*EXTENSION_REASON_PREFIXES) }
    muted = MutedProblem::Filter.new(self)
    current = Integration.health_reasons(self).map(&:to_h).reject { |reason| muted.mute?(reason) }.as_json
    stored.sort_by(&:to_json) != current.sort_by(&:to_json)
  end

  private

  # A server already to watch that gains a problem (reboot required on top of
  # a full disk) is logged again with the new reasons only, so that the
  # notification names what just went wrong.
  # Without previous reasons (nil), only the changes of state are logged.
  def record_state_change(previous, previous_reasons, result, kinds)
    return if previous.nil? || previous == "unknown" || result.state.nil? || result.state == "unknown"

    reasons = result.reasons.map(&:to_h)
    if previous != result.state
      Activity.record!(kinds.fetch(result.state), server: self, user: nil, reasons: reasons.first(3))
    elsif result.state != "ok" && previous_reasons && (added = Inventory::HealthStatus.new_reasons(previous_reasons, reasons)).any?
      Activity.record!(kinds.fetch(result.state), server: self, user: nil, reasons: added.first(3), new_reasons: true)
    end
  end

  # The last ping and SSH results no longer apply once the address changes.
  def reset_reachability
    self.reachable = nil
    self.last_checked_at = nil
    self.ping_failures = 0
    self.last_reachable_at = nil
    self.ssh_ok = nil
    self.ssh_checked_at = nil
  end

  def extra_addresses_must_be_ips
    invalid = extra_addresses.reject { |address| Inventory::IpScope.ip?(address) }
    errors.add(:extra_addresses_text, :invalid_ips, addresses: invalid.join(", ")) if invalid.any?
  end

  def expected_containers_must_be_names
    invalid = expected_container_names.grep_v(CONTAINER_NAME)
    errors.add(:expected_containers, :invalid_names, names: invalid.join(", ")) if invalid.any?
  end

  def expected_ports_must_be_valid
    invalid = Inventory::PortList.new(expected_ports).invalid
    errors.add(:expected_ports, :invalid_ports, ports: invalid.join(", ")) if invalid.any?
  end

  def host_must_be_an_ip_or_hostname
    return if host.blank?
    return if host.match?(Resolv::IPv4::Regex) || host.match?(Resolv::IPv6::Regex) || host.match?(HOSTNAME_REGEXP)

    errors.add(:host, :invalid)
  end
end
