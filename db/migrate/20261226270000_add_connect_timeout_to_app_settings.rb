class AddConnectTimeoutToAppSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :connect_timeout, :integer
  end
end
