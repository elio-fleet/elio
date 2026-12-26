# History of the health charts and of the probes kept longer: one row a day once the detail is too old.
class AddHistoryOfCharts < ActiveRecord::Migration[8.1]
  def change
    # A day older than the detailed history is kept as one row: its averages
    # (the existing columns) and its maxima.
    change_table :inventory_health_samples, bulk: true do |t|
      t.float :load_max
      t.float :memory_max
      t.float :disk_max
      t.boolean :daily, null: false, default: false
    end

    create_table :uptime_kuma_samples do |t|
      t.references :uptime_kuma_monitor, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.datetime :recorded_at, null: false
      t.float :response_time_ms, null: false
      t.index [ :uptime_kuma_monitor_id, :recorded_at ]
      t.index :recorded_at
    end
  end
end
