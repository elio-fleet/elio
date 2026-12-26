# The Debian / Ubuntu releases (and other systems) of the fleet, with the end
# of their security support and their servers: the ones out of support first,
# then by date, the unknown ones last. Shown on the updates page, summed up on
# the overview, and announced ALERT_MONTHS before the end.
module Inventory::OsReleases
  LABELS = { "debian" => "Debian", "ubuntu" => "Ubuntu" }.freeze
  # Announced once at each of these numbers of months before the end; once
  # past, it is a health reason of each server (health.unsupported).
  ALERT_MONTHS = [ 3, 6 ].freeze

  Release = Data.define(:key, :name, :status, :servers) do
    # 3 or 6: the end is at most that many months away; nil when further, past or unknown.
    def months_left(today: Date.current)
      ALERT_MONTHS.find { |months| today >= status.date - months.months } if status.known? && !status.ended?
    end
  end

  def self.of(servers)
    servers.select { |server| server.os_name.present? }.group_by { |server| key(server) }.map do |key, group|
      first = group.first
      Release.new(key: key, name: label(first), status: Inventory::EndOfLife.status(first.os_id, first.os_version), servers: group.sort_by { |server| server.name.downcase })
    end.sort_by { |release| [ release.status.date || Date.new(9999), release.name ] }
  end

  # Logs os_support_ending, one for each release (not for each server). What
  # was announced is kept in the settings: the journal may be purged.
  def self.alert_ending!
    due = of(Server.where.not(os_name: nil).select(:id, :name, :os_id, :os_name, :os_version)).select(&:months_left)
    return if due.none? { |release| to_announce?(release) }

    AdvisoryLock.try("os_support_alerts") do
      AppSetting.current.reload
      due.select { |release| to_announce?(release) }.each do |release|
        AppSetting.current.update_columns(os_support_alerts: AppSetting.current.os_support_alerts.merge(release.key => release.months_left))
        Activity.record!(:os_support_ending, user: nil, name: release.name, date: release.status.date.iso8601, months: release.months_left,
                                             count: release.servers.size, servers: release.servers.map(&:name).first(5))
      end
    end
  end

  def self.to_announce?(release)
    announced = AppSetting.current.os_support_alerts[release.key]
    announced.nil? || release.months_left < announced
  end

  # Point releases together: "debian 12" for 12.7, "ubuntu 24.04".
  def self.key(server)
    LABELS.key?(server.os_id) ? "#{server.os_id} #{version(server)}" : server.os_name
  end

  def self.label(server)
    LABELS.key?(server.os_id) ? "#{LABELS[server.os_id]} #{version(server)}".strip : server.os_name
  end

  def self.version(server) = server.os_id == "debian" ? server.os_version.to_s.split(".").first : server.os_version
  private_class_method :to_announce?, :key, :label, :version
end
