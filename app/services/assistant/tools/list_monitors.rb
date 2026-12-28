# The probes of Uptime Kuma.
class Assistant::Tools::ListMonitors < Assistant::Tool
  describe "list_monitors", "The Uptime Kuma probes: state, response time, uptime, days left on the certificate, and the server each one watches.", category: "extensions",
           properties: { server: SERVER, state: { type: "string", enum: UptimeKumaMonitor::STATUSES.values }, search: SEARCH.merge(description: "Part of the name of the probe or of its server."), page: PAGE }

  def self.available?(categories) = super && Integration.enabled?(:uptime_kuma)

  def answer(server: nil, state: nil, search: nil, page: 1)
    monitors = UptimeKumaMonitor.includes(:server).by_name
    monitors = monitors.where(server: find_server(server)) if server
    monitors = monitors.where(status: UptimeKumaMonitor::STATUSES.key(state)) if state
    monitors = monitors.select { |monitor| text_found?(search, monitor.name, monitor.server&.name) } if search
    { **paged(:monitors, monitors, page) { |monitor| row(monitor) }, synchronized_at: time(Integration.find_by(kind: "uptime_kuma")&.last_synced_at), url: link(routes.monitors_path) }
  end

  private

  def row(monitor)
    { name: shareable(monitor.name), type: monitor.monitor_type, target: (monitor.target if reads?(:addresses)), state: monitor.state, state_since: time(monitor.status_changed_at),
      server: monitor.server&.name, response_ms: monitor.response_time_ms, uptime_ratio_by_days: monitor.uptime.presence, certificate_days_left: monitor.cert_days_remaining }.compact
  end
end
