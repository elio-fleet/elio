# Availability of the SSH port of each server: checks made and answered, hour by hour.
class CreateReachabilityHours < ActiveRecord::Migration[8.1]
  def change
    create_table :reachability_hours do |t|
      t.references :server, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.datetime :hour, null: false
      t.integer :checks, null: false, default: 0
      t.integer :reached, null: false, default: 0
      t.index [ :server_id, :hour ], unique: true
      t.index :hour
    end
  end
end
