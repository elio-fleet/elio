# Alerts on the DNS of the fleet: the known addresses outside it (never
# reported) and the CNAMEs to a name that does not exist.
class AddDnsAlertOptionsToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :dns_known_addresses, :jsonb, default: [], null: false
    add_column :app_settings, :dns_alert_dangling, :boolean, default: false, null: false
  end
end
