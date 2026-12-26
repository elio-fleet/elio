# The time zone the servers should be on: another one is told on the server (blank: not checked).
class AddExpectedTimeZoneToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :expected_time_zone, :string
  end
end
