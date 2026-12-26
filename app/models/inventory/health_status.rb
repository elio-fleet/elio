# Health state of a server from its last inventory and its thresholds
# (Inventory::HealthThresholds): ok, warn or crit with the reasons, or unknown before any health
# collection. Unreachability is shown on top of it (Server#health_state).
class Inventory::HealthStatus
  # A reason is stored as its translation key and parameters (servers.health_reasons,
  # activities), and written in the reader's language when shown. `percent`,
  # `load` and `count` parameters are formatted by the language's rules.
  Reason = Data.define(:tone, :key, :params) do
    def initialize(tone:, key:, params: {}) = super(tone: tone, key: key, params: params.stringify_keys)

    def text = Inventory::HealthStatus.text(to_h)

    def to_h = { "tone" => tone, "key" => key, "params" => params }
  end
  Result = Data.define(:state, :reasons)

  # The text of a stored reason ({ "key", "params" }), or of an older one ({ "text" }).
  def self.text(reason)
    return reason.to_s unless reason.is_a?(Hash)
    return reason["text"].to_s unless reason["key"]

    params = (reason["params"] || {}).to_h do |name, value|
      # A `*_key` parameter is a translation key, translated when shown.
      name.to_s.end_with?("_key") ? [ name.to_s.delete_suffix("_key").to_sym, I18n.t(value) ] : [ name.to_sym, format_param(name.to_s, value) ]
    end
    params[:count] = reason.dig("params", "count") if reason.dig("params", "count")
    # Docker reasons about several containers stored before they were named (activities).
    params[:containers] ||= "…" if reason["key"].to_s.start_with?("health.containers_")
    I18n.t(reason["key"], **params)
  end

  def self.format_param(name, value)
    case name
    when "percent" then ActiveSupport::NumberHelper.number_to_percentage(value, precision: 0, locale: I18n.locale)
    when "ratio" then ActiveSupport::NumberHelper.number_to_percentage(value, precision: 2, locale: I18n.locale)
    when "load" then ActiveSupport::NumberHelper.number_to_rounded(value, precision: 1, strip_insignificant_zeros: true, locale: I18n.locale)
    when "names" then Array(value).to_sentence(locale: I18n.locale)
    when "first_names", "containers" then Array(value).join(", ")
    else value
    end
  end

  # Parameters that measure a problem rather than name it: a disk going from
  # 91 to 92 % is the same problem, a second failed service is a new one.
  MEASURES = %w[percent ratio load count].freeze
  # Parameters that detail a problem without being part of it: every item of
  # a reason about several (kept to compare two readings, never shown), the
  # first ones named in its text.
  DETAILS = %w[names_all containers ports].freeze
  PORT_KEYS = %w[health.port_unexpected health.ports_unexpected].freeze
  CVE_KEYS = %w[health.vulnerability health.vulnerabilities].freeze

  # The stored reasons of `current` that were not in `previous`, or that went
  # from warn to crit (Server#refresh_health! logs them). The reasons about
  # one or several items of the same family (units, containers, timers, ports)
  # are one problem whatever their number: new only when an item appears, not
  # when one of them recovers and the text changes. So are the CVEs, whose new
  # ones have an event of their own (vulnerability_found).
  def self.new_reasons(previous, current)
    tones = Array(previous).to_h { |reason| [ identity(reason), reason["tone"] ] }
    before = Array(previous).group_by { |reason| family(reason) }
    Array(current).select do |reason|
      known = before[family(reason)] if family(reason)
      next new_items?(known, reason) if known

      tone = tones[identity(reason)]
      tone.nil? || (reason["tone"] == "crit" && tone != "crit")
    end
  end

  def self.identity(reason)
    return reason.to_s unless reason.is_a?(Hash)

    [ reason["key"] || reason["text"], (reason["params"] || {}).to_h.except(*MEASURES, *DETAILS) ]
  end

  def self.family(reason)
    return unless reason.is_a?(Hash)

    key = reason["key"]
    MutedProblem::FAMILIES[key] || ("port" if PORT_KEYS.include?(key)) || ("cve" if CVE_KEYS.include?(key))
  end

  # Whether a reason names an item the previous ones of its family did not.
  # Not when one of them does not name them all (stored before `names_all`).
  def self.new_items?(previous, reason)
    before = previous.map { |known| item_names(known) }
    now = item_names(reason)
    before.all?(&:any?) && now.any? && (now - before.flatten).any?
  end

  def self.item_names(reason)
    params = reason["params"] || {}
    MutedProblem.names(reason).presence || [ params["port"] ].compact
  end
  private_class_method :new_items?, :item_names

  def self.reason(tone, key, **params) = Reason.new(tone: tone, key: key.to_s.include?(".") ? key.to_s : "health.#{key}", params: params)

  def self.evaluate(server, settings: AppSetting.current) = new(server, settings).evaluate

  # Version of the rules that compute the reasons: raise it when a reason is
  # added, removed or stored differently. After an upgrade, the first tick of
  # RunDueAutomationsJob computes the health of every server again (with the
  # whole schema of the release, unlike a migration that runs before the
  # following ones).
  # 2: Docker (containers, images and their CVEs) moved to Inventory::DockerStatus.
  # 3: no "OVH firewall disabled" reason for IPv6 blocks (OVH has no firewall for IPv6).
  # 4: Coolify backups (integrations.coolify.health.*).
  # 5: failed units named (health.units_failed / units_failed_more).
  # 6: processes killed for lack of memory in the last 24 hours (health.oom_kills).
  # 7: every failed unit kept with the reason that names only the first ones (names_all).
  # 8: Docker reasons name their containers, expected containers not running
  #    (containers_missing), nothing about containers just after a boot.
  # 9: thresholds of the server and its groups, inodes and swap thresholds of their own (health.swap).
  # 10: a Coolify backup is late after the time between two runs of its schedule when longer than the setting.
  # 11: alert severity of the server's groups, exploited CVEs (KEV) alert whatever their severity.
  # 12: every timer and container kept with the reasons that count them (names_all), problems set aside left out (MutedProblem).
  # 13: one OVHcloud reason per kind of problem, whatever the number of addresses.
  # 14: every unexpected port kept with the reason that counts them (names_all).
  VERSION = 14

  def self.refresh_outdated!
    setting = AppSetting.current
    return if setting.health_version >= VERSION

    AdvisoryLock.try("health_version") do
      Server.refresh_health_together!(new_reasons: false)
      setting.update_columns(health_version: VERSION)
    end
  end

  def initialize(server, settings)
    @server = server
    @settings = settings
    @thresholds = Inventory::HealthThresholds.new(server, settings)
    @health = server.inventory("health")
    @os = server.inventory("os")
    @muted = MutedProblem::Filter.new(server)
  end

  def evaluate
    reasons = [ *access_reasons, *disk_reasons, *memory_reasons, *swap_reasons, *load_reasons, *system_reasons, *scheduled_task_reasons, *vulnerability_reasons, *port_reasons, *Integration.health_reasons(@server) ]
    reasons = reasons.reject { |reason| @muted.mute?(reason.to_h) }
    reasons = reasons.sort_by { |reason| reason.tone == "crit" ? 0 : 1 }
    state = if reasons.any? { |reason| reason.tone == "crit" } then "crit"
    elsif reasons.any? then "warn"
    elsif @health&.collected? then "ok"
    else "unknown"
    end
    Result.new(state: state, reasons: reasons)
  end

  private

  def data = @health&.collected? ? @health.data : {}

  def access_reasons
    @server.ssh_ok == false ? [ self.class.reason("crit", :key_refused) ] : []
  end

  def disk_reasons
    Array(data["disks"]).flat_map do |disk|
      [ threshold_reason(:disk, disk["used_percent"], @thresholds.disk_warn, @thresholds.disk_crit, mount: disk["mount"]),
        threshold_reason(:inodes, disk["inodes_used_percent"], @thresholds.inodes_warn, @thresholds.inodes_crit, mount: disk["mount"]) ].compact
    end
  end

  def memory_reasons
    [ threshold_reason(:memory, data.dig("memory", "used_percent"), @thresholds.memory_warn, @thresholds.memory_crit, sampled: :memory_percent) ].compact
  end

  def swap_reasons
    [ threshold_reason(:swap, data.dig("swap", "used_percent"), @thresholds.swap_warn, @thresholds.swap_crit) ].compact
  end

  # The load is compared in percent of the processors, like its history
  # (Inventory::HealthSample#load_percent).
  def load_reasons
    load, cpus = data["load"]&.first, data["cpus"]
    return [] unless load && cpus.to_i.positive?
    return [] unless threshold_tone(load * 100.0 / cpus, @thresholds.load_warn.to_f * 100, nil, sampled: :load_percent)

    [ self.class.reason("warn", :load, load: load.round(1), count: cpus) ]
  end

  def system_reasons
    reasons = []
    reasons << self.class.reason("warn", :reboot_required) if data["reboot_required"]
    failed_units = @muted.names("unit_failed", Array(data["failed_units"]))
    reasons << failed_units_reason(failed_units) if failed_units.any?
    reasons << self.class.reason("warn", :clock) if data["ntp_synchronized"] == false
    reasons << self.class.reason("warn", :oom_kills, count: oom_kills) if oom_kills.positive?
    if @os&.collected? && Inventory::EndOfLife.status(@os.data["id"], @os.data["version_id"]).ended?
      reasons << self.class.reason("warn", :unsupported, name: @os.data["name"])
    elsif package_lists_age && package_lists_age >= PACKAGE_LISTS_MAX_AGE
      reasons << self.class.reason("warn", :package_lists_old, count: package_lists_age)
    end
    reasons
  end

  # Days without new package lists from which the pending updates cannot be
  # trusted: the security repositories change almost every day. Not said of a
  # system no longer supported, whose lists do not change any more.
  PACKAGE_LISTS_MAX_AGE = 30

  def package_lists_age
    at = Time.zone.parse(data["package_lists_at"].to_s) or return

    ((Time.current - at) / 1.day).floor
  end

  # Processes the kernel killed for lack of memory in the last
  # Inventory::Collectors::Health::OOM_WINDOW (events kept by the collector).
  def oom_kills
    window = Inventory::Collectors::Health::OOM_WINDOW.ago
    Array(data["oom_kill_events"]).sum { |event| Time.zone.parse(event["at"].to_s)&.after?(window) ? event["count"].to_i : 0 }
  end

  # The failed units by name ("nginx", "mnt-backup.mount"): all of them up to
  # FAILED_UNITS_NAMED, else the first ones and how many more.
  FAILED_UNITS_NAMED = 3

  def failed_units_reason(units)
    names = units.map { |unit| unit.delete_suffix(".service") }
    return self.class.reason("warn", :service_failed, name: names.first) if names.one?
    return self.class.reason("warn", :units_failed, names: names) if names.size <= FAILED_UNITS_NAMED

    self.class.reason("warn", :units_failed_more, first_names: names.first(FAILED_UNITS_NAMED - 1), count: names.size - (FAILED_UNITS_NAMED - 1), names_all: names)
  end

  def scheduled_task_reasons
    tasks = @server.inventory("scheduled_tasks")
    timers = tasks&.collected? ? Array(tasks.data["timers"]) : []
    [ [ timers.select { |timer| timer["failed"] }, "failed" ], [ timers.select { |timer| timer["late"] && !timer["failed"] }, "late" ] ].filter_map do |list, state|
      names = @muted.names("timer_#{state}", list.map { |timer| timer["name"].delete_suffix(".timer") })
      next if names.empty?

      names.one? ? self.class.reason("warn", :"timer_#{state}", name: names.first) : self.class.reason("warn", :"timers_#{state}", count: names.size, names_all: names)
    end
  end

  # Fixable CVEs of the server's own packages from its alert severity, or
  # exploited (VulnerabilityAlert; those of its Docker images: Inventory::DockerStatus).
  def vulnerability_reasons
    cves = @server.server_vulnerabilities.host.alerting(VulnerabilityAlert.severity_for(@server, @settings)).distinct.pluck(:cve)
    return [] if cves.empty?

    [ cves.one? ? self.class.reason("crit", :vulnerability, cve: cves.first) : self.class.reason("crit", :vulnerabilities, count: cves.size) ]
  end

  def port_reasons
    unexpected = Inventory::PortAnalysis.new(@server).unexpected_ports
    return [] if unexpected.empty?

    [ unexpected.one? ? self.class.reason("warn", :port_unexpected, port: unexpected.first.key) : self.class.reason("warn", :ports_unexpected, count: unexpected.size, ports: unexpected.map(&:key).first(3).join(", "), names_all: unexpected.map(&:key)) ]
  end

  # The percentage is formatted by the language ("83 %" with a non-breaking
  # space in French, so that it never splits at the end of a line).
  # `sampled`: the column of Inventory::HealthSample that holds the history
  # of the value, to wait AppSetting#health_sustained_minutes before it counts.
  def threshold_reason(key, value, warn, crit, sampled: nil, **params)
    tone = threshold_tone(value, warn, crit, sampled: sampled)
    self.class.reason(tone, key, percent: value.round, **params) if tone
  end

  # "crit", "warn" or nil; a blank threshold is not watched.
  def threshold_tone(value, warn, crit, sampled: nil)
    return unless value

    [ [ "crit", crit ], [ "warn", warn ] ].find { |_, limit| limit && value >= limit && sustained?(sampled, limit) }&.first
  end

  # Whether the readings stayed at or beyond `limit` for the last
  # health_sustained_minutes: the reading at the start of that period and
  # every one since. Without a reading that old, not yet.
  def sustained?(column, limit)
    minutes = @settings.health_sustained_minutes.to_i
    return true if column.nil? || minutes.zero?

    samples = @server.health_samples
    start = samples.where(collected_at: ..(@health.collected_at - minutes.minutes)).maximum(:collected_at)
    start.present? && samples.where(collected_at: start..).where(column => ...limit).none?
  end
end
