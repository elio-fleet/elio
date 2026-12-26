class AddExpectedTimeZoneToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :expected_time_zone, :string
  end
end
