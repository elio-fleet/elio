# How long the activity log and the health history are kept, chosen in the
# settings. activity_retention_days: null = ELIO_ACTIVITY_RETENTION_DAYS;
# critical_retention_days: null = like the other events; 0 = kept for ever.
class AddRetentionToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :activity_retention_days, :integer
    add_column :app_settings, :critical_retention_days, :integer
    add_column :app_settings, :health_retention_days, :integer, default: 30, null: false
  end
end
