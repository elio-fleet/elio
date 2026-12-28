# Application-wide settings (a single row).
class AppSetting < ApplicationRecord
  include Localized
  include Ipv6Ports
  localized :default_locale, allow_nil: false

  validates :health_disk_warn, :health_disk_crit, :health_inodes_warn, :health_inodes_crit, :health_memory_warn, :health_memory_crit,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 100 }
  # Blank: the swap is not watched.
  validates :health_swap_warn, :health_swap_crit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 100 }, allow_nil: true
  # How long a load or memory reading must stay beyond its threshold before it
  # counts (Inventory::HealthStatus), so that a short peak raises nothing.
  validates :health_sustained_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 1440 }
  validates :health_load_warn, numericality: { greater_than: 0, less_than_or_equal_to: 50 }
  validate :warning_thresholds_below_critical
  # From which severity a fixable CVE is a critical health reason and an activity ("none": never).
  # Debian rates few issues (most are "not yet assigned"): "any" alerts on every fixable one.
  VULNERABILITY_ALERTS = %w[critical high medium any none].freeze

  # `servers`: { severity => servers it would make critical } (VulnerabilityAlert.preview), shown after each label.
  def self.vulnerability_alert_options(servers = {})
    VULNERABILITY_ALERTS.map do |key|
      label = I18n.t("app_setting.vulnerability_alerts.#{key}")
      [ servers.key?(key) ? I18n.t("app_setting.vulnerability_alert_preview", label: label, count: servers[key]) : label, key ]
    end
  end
  validates :vulnerability_alert_severity, inclusion: { in: VULNERABILITY_ALERTS }
  # The same for the CVEs of the Docker images; blank: the severity of their server.
  validates :image_vulnerability_alert_severity, inclusion: { in: VULNERABILITY_ALERTS }, allow_nil: true
  normalizes :image_vulnerability_alert_severity, with: ->(value) { value.presence }
  # Colours of the CVSS scores: three bands, each from a score (0 to 10, increasing).
  SCORE_COLORS = %w[green orange red violet blue gray].freeze

  def self.score_color_options = SCORE_COLORS.map { |key| [ I18n.t("app_setting.score_colors.#{key}"), key ] }
  validate :score_bands_valid

  # Colour of a score ("green"…), nil without a score.
  def score_color(score)
    return if score.nil?

    score_bands.sort_by { |band| band["from"].to_f }.reverse.find { |band| score.to_f >= band["from"].to_f }&.dig("color") || score_bands.first["color"]
  end

  # From the settings form: { "0" => { "from" => "0", "color" => "green" }, … }.
  def score_bands_form=(values)
    self.score_bands = values.to_h.values.map { |band| { "from" => band["from"].to_s.tr(",", ".").to_f, "color" => band["color"].to_s } }
  end

  # Shown at the top of the overview (Markdown).
  normalizes :fleet_note, with: ->(value) { value.to_s.gsub("\r\n", "\n").strip.presence }
  validates :fleet_note, length: { maximum: ServerNote::MAX_LENGTH }

  # Instructions of the administrator added at the end of each prompt for an AI.
  PROMPT_KINDS = %w[monitors firewall updates ssh].freeze
  PROMPT_INSTRUCTIONS_MAX = 2000
  validate :prompt_instructions_valid

  def prompt_instruction(kind) = prompt_instructions[kind.to_s].to_s.strip.presence

  # From the settings form: { "monitors" => "…", "firewall" => "…" }, blanks dropped.
  def prompt_instructions_form=(values)
    self.prompt_instructions = PROMPT_KINDS.to_h { |kind| [ kind, values.to_h[kind].to_s.strip.gsub("\r\n", "\n") ] }.compact_blank
  end

  # Addresses outside the fleet that are known (a CDN, a partner): their DNS
  # records are not reported. IPs or CIDR ranges.
  validate { errors.add(:dns_known_addresses, :invalid) unless dns_known_addresses.all? { |value| self.class.ip_range?(value) } }

  # From the settings form: separated by commas, spaces or lines.
  def dns_known_addresses_text=(text)
    self.dns_known_addresses = text.to_s.split(/[\s,;]+/).compact_blank.uniq
  end

  def self.ip_range?(value)
    IPAddr.new(value).present?
  rescue IPAddr::Error
    false
  end

  # Time zone the servers should be on (their logs, their cron); blank: not
  # compared. A server on another one says so in its System card, no alert.
  normalizes :expected_time_zone, with: ->(value) { value.strip.presence }
  validates :expected_time_zone, inclusion: { in: ->(_) { NotificationChannel.time_zones.map(&:last) } }, allow_nil: true

  # Whether a server on this zone shows another hour than the expected one.
  # Compared by their clocks, not by name: UTC and Etc/UTC, or Paris and
  # Madrid, are the same hour all year.
  def unexpected_time_zone?(name)
    expected_time_zone.present? && name.present? && name != expected_time_zone && self.class.clock_of(name) != self.class.clock_of(expected_time_zone)
  end

  # The offset from UTC each month of the year; the name itself for a zone Elio does not know.
  def self.clock_of(name, year = Time.current.year)
    zone = TZInfo::Timezone.get(name)
    (1..12).map { |month| zone.period_for_utc(Time.utc(year, month, 15)).utc_total_offset }
  rescue TZInfo::InvalidTimezoneIdentifier
    name
  end

  # Servers handled at the same time by one task (BoundedParallel); blank:
  # the variable of the installation.
  MAX_PARALLEL_SERVERS = 20
  validates :parallel_servers, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_PARALLEL_SERVERS }, allow_nil: true

  def parallel_limit = parallel_servers || Elio::Env.integer("ELIO_PARALLEL_LIMIT")

  # Seconds given to a server to accept a connection (the port check, each step
  # of the diagnosis, the SSH login); blank: the delay of each of them.
  CONNECT_TIMEOUTS = 2..60
  validates :connect_timeout, numericality: { only_integer: true, in: CONNECT_TIMEOUTS }, allow_nil: true

  # Days of activity log and of health history kept (PurgeActivitiesJob,
  # Inventory::HealthSample). The charts go back 30 days at least.
  RETENTION_FIELDS = %i[activity_retention_days critical_retention_days health_retention_days].freeze
  MAX_RETENTION_DAYS = 3650
  validates :activity_retention_days, :critical_retention_days,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_RETENTION_DAYS }, allow_nil: true
  validates :health_retention_days, numericality: { only_integer: true, greater_than_or_equal_to: 30, less_than_or_equal_to: MAX_RETENTION_DAYS }
  validate :critical_events_kept_as_long_as_the_others

  # 0: kept for ever.
  def activity_days = activity_retention_days || Elio::Env.integer("ELIO_ACTIVITY_RETENTION_DAYS")

  def critical_activity_days = critical_retention_days || activity_days

  # What the AI assistants may read (Assistant::CATEGORIES), in the order of the list.
  normalizes :assistant_categories, with: ->(values) { Assistant::CATEGORIES & Array(values).map(&:to_s) }

  # "registry user token" lines (ImageRegistry::Credentials).
  encrypts :docker_registry_credentials

  def self.current = first || create!

  private

  def critical_events_kept_as_long_as_the_others
    return if critical_retention_days.nil? || critical_retention_days.zero? || errors.include?(:activity_retention_days)

    errors.add(:critical_retention_days, :shorter_than_others) if activity_days.zero? || critical_retention_days < activity_days
  end

  def prompt_instructions_valid
    errors.add(:prompt_instructions, :invalid) unless prompt_instructions.is_a?(Hash) && (prompt_instructions.keys - PROMPT_KINDS).empty?
    too_long = PROMPT_KINDS.select { |kind| prompt_instructions.is_a?(Hash) && prompt_instructions[kind].to_s.size > PROMPT_INSTRUCTIONS_MAX }
    errors.add(:prompt_instructions, :too_long, count: PROMPT_INSTRUCTIONS_MAX) if too_long.any?
  end

  def score_bands_valid
    froms = score_bands.map { |band| band["from"].to_f }
    errors.add(:score_bands, I18n.t("app_setting.three_bands")) unless score_bands.size == 3
    errors.add(:score_bands, I18n.t("app_setting.band_range")) unless froms.first&.zero? && froms == froms.sort && froms.uniq.size == froms.size && froms.all? { |from| from.between?(0, 10) }
    errors.add(:score_bands, I18n.t("app_setting.unknown_color")) unless score_bands.all? { |band| SCORE_COLORS.include?(band["color"]) }
  end

  def warning_thresholds_below_critical
    Inventory::HealthThresholds::PAIRS.each do |pair|
      warn, crit = public_send("health_#{pair}_warn"), public_send("health_#{pair}_crit")
      errors.add(:"health_#{pair}_warn", :less_than, count: crit) if Inventory::HealthThresholds.below_critical?(warn, crit) == false
    end
  end
end
