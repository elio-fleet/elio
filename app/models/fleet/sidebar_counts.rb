# Counts shown next to the entries of the sidebar. Coloured only when there is
# something to handle (the rule of the design system); cheap queries only,
# since the sidebar is on every page.
class SidebarCounts
  # `hint`: what is counted, the tooltip of the entry.
  Count = Data.define(:value, :tone, :hint)

  def initialize(settings: AppSetting.current)
    @settings = settings
  end

  ENTRIES = %i[servers vulnerabilities docker scheduled_tasks temporary_accesses running_tasks].freeze

  # { entry => its Count, nil when there is nothing to show }, read once.
  def to_h = @to_h ||= ENTRIES.index_with { |entry| public_send(entry) }

  # The unreachable servers in red, else the total.
  def servers
    total = Server.count
    unreachable = Server.where(reachable: false).count
    return count(unreachable, :crit, :unreachable, total: total) if unreachable.positive?

    count(total, nil, :servers)
  end

  # The temporary accesses under way.
  def temporary_accesses
    active = TemporaryAccess.active.count
    count(active, nil, :temporary_accesses) if active.positive?
  end

  # Fixable CVEs of the servers' own packages that alert (what makes a server critical).
  def vulnerabilities
    cves = VulnerabilityCount.fixable_now(@settings.vulnerability_alert_severity)
    count(cves, :crit, :vulnerabilities) if cves.positive?
  end

  def docker
    critical = Server.where(docker_status: "crit").count
    return count(critical, :crit, :docker_critical) if critical.positive?

    warning = Server.where(docker_status: "warn").count
    count(warning, :warn, :docker_warning) if warning.positive?
  end

  # Servers with a scheduled task (timer) failed or late.
  def scheduled_tasks
    servers = Server.where("EXISTS (SELECT 1 FROM jsonb_array_elements(servers.health_reasons) reason WHERE reason->>'key' LIKE 'health.timer%')").count
    count(servers, :warn, :scheduled_tasks) if servers.positive?
  end

  def running_tasks
    running = BackgroundTask.unfinished.count
    count(running, nil, :running_tasks) if running.positive?
  end

  private

  def count(value, tone, hint, **options) = Count.new(value, tone, I18n.t("sidebar_counts.#{hint}", count: value, **options))
end
