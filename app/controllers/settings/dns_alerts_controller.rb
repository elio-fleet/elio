# Settings → Extensions → DNS: the alerts common to every DNS source
# (outside the fleet, server without a DNS name, records that differ between
# sources, CNAME to a missing name). Administrators.
class Settings::DnsAlertsController < ApplicationController
  require_permission :administer

  def update
    settings = AppSetting.current
    values = params.expect(dns_alerts: [ :outside, :without_name, :conflict, :dangling, :known_addresses, ignored_group_ids: [] ])
    settings.dns_known_addresses_text = values[:known_addresses] if values.key?(:known_addresses)
    return redirect_to(settings_integrations_path(anchor: "dns-alerts"), alert: t("settings.dns_alerts.invalid_addresses"), status: :see_other) unless settings.valid?

    settings.update!(dns_alert_outside: values[:outside] == "1", dns_alert_without_name: values[:without_name] == "1", dns_alert_conflict: values[:conflict] == "1", dns_alert_dangling: values[:dangling] == "1",
                     dns_without_name_ignored_group_ids: Array(values[:ignored_group_ids]).compact_blank.map(&:to_i) & ServerGroup.ids)
    Server.refresh_health_together!(Server.includes(:inventory_snapshots))
    redirect_to settings_integrations_path(anchor: "dns-alerts"), notice: t("settings.dns_alerts.saved"), status: :see_other
  end
end
