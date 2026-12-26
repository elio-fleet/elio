# Display of the Uptime Kuma probes (UptimeKumaMonitor).
module UptimeKumaHelper
  # Tone of each state (labels: uptime_kuma_helper.states.*).
  MONITOR_STATES = { "up" => :good, "down" => :crit, "pending" => :warn, "maintenance" => :neutral, "unknown" => :neutral }.freeze

  def monitor_status_badge(monitor)
    status_badge(MONITOR_STATES.fetch(monitor.state), t("uptime_kuma_helper.states.#{monitor.state}"), class: "monitor-status", data: { state: monitor.state })
  end

  # 0.99625 → "99,63 %"
  def uptime_percent(ratio)
    return tag.span("—", class: "text-ink-3") unless ratio

    percent = ratio * 100
    text = number_to_percentage(percent, precision: percent >= 99.995 ? 0 : 2)
    tag.span(text, class: "tabular-nums #{percent < 99 ? "text-warn-ink" : ""}")
  end

  # Which address of the server the probe reaches: "10.8.0.100 · wg0 (VPN)".
  def monitor_via(monitor)
    return unless monitor.server

    address = monitor.matched_address || (monitor.hostname if Inventory::IpScope.ip?(monitor.hostname))
    interface = address && Array(monitor.server.inventory("network")&.data&.dig("addresses")).find { |entry| entry["address"] == address }
    return if address.nil? || (interface.nil? && address == monitor.hostname) # (nothing more than the target)

    [ address, (interface && "#{interface["interface"]} (#{interface_kind_label(interface["kind"])})") ].compact.join(" · ")
  end

  # The response times of the last 24 hours (UptimeKumaSample.last_day).
  def response_sparkline(times)
    return if times.to_a.size < 2

    low, high = times.minmax.map { |time| number_with_precision(time, precision: 0) }
    sparkline times, max: times.max * 1.1, width: 72, height: 16, title: t("uptime_kuma_helper.response_over_24_h", low: low, high: high)
  end

  # Uptime Kuma counts the days left; the date is easier to plan with.
  def certificate_expiry(monitor)
    return tag.span("—", class: "text-ink-3") unless (days = monitor.cert_days_remaining)

    @kuma_synced_at ||= Integration.find_by(kind: "uptime_kuma")&.last_synced_at || Time.current
    tone = days <= 7 ? "font-medium text-crit-ink" : (days <= 14 ? "text-warn-ink" : "text-ink-2")
    tag.span(class: "certificate-expiry #{tone}") do
      safe_join([ l((@kuma_synced_at + days.days).to_date, format: :long), tag.span(days.negative? ? t("uptime_kuma_helper.expired") : t("uptime_kuma_helper.days", count: days), class: "block text-[11px]") ])
    end
  end

  def monitor_match_label(monitor) = monitor.matched_by.presence && t("uptime_kuma_monitor.matches.#{monitor.matched_by}", default: "")

  # Why the probe is attached to no server (Matcher#explain), nil when unknown
  # (probes stored before Elio explained it).
  def monitor_unmatched_reason(monitor)
    key = "uptime_kuma_monitor.unmatched.#{monitor.unmatched_reason["key"]}"
    t(key, **monitor.unmatched_reason["params"].to_h.symbolize_keys) if monitor.unmatched_reason["key"].present? && I18n.exists?(key)
  end

  # Probes attached by hand (to a server or to none), read once per page.
  def manual_monitor_ids
    @manual_monitor_ids ||= IntegrationLink.joins(:integration).where(integrations: { kind: "uptime_kuma" }).pluck(:external_id).to_set
  end
end
