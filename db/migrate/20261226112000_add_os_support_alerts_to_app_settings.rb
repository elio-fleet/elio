# The ends of support already announced: { "ubuntu 22.04" => 6 } (months
# before the end), so that each is announced once at 6 then at 3 months.
class AddOsSupportAlertsToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :os_support_alerts, :jsonb, default: {}, null: false
  end
end
