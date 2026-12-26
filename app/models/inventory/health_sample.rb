# One point of a server's health history (load, memory and fullest disk, in
# percent), written at each health collection and kept as long as the settings
# say (AppSetting#health_retention_days, 30 days by default). Past DETAILED,
# a day becomes one row (daily): its averages, and its maxima in *_max.
class Inventory::HealthSample < ApplicationRecord
  DETAILED = 30.days

  belongs_to :server

  scope :since, ->(time) { where(collected_at: time..).order(:collected_at) }

  # In batches: a shorter retention may delete months at once. Returns how many.
  def self.purge!(now: Time.current)
    where(collected_at: ...(now - AppSetting.current.health_retention_days.days)).in_batches.delete_all
  end

  # Whole days only (UTC, like the buckets of Inventory::HealthHistory), so
  # that each day is summed up once. Returns how many rows went away.
  def self.roll_up!(now: Time.current)
    before = (now - DETAILED).utc.beginning_of_day
    where(daily: false, collected_at: ...before).distinct.pluck(:server_id).sum do |server_id|
      old = where(server_id: server_id, daily: false, collected_at: ...before)
      transaction do
        days = old.group(Arel.sql("date_trunc('day', collected_at)"))
                  .pluck(*%w[max(collected_at) avg(load_percent) avg(memory_percent) avg(disk_percent) max(load_percent) max(memory_percent) max(disk_percent)].map { |sql| Arel.sql(sql) })
        removed = old.delete_all
        insert_all!(days.map { |values| %i[collected_at load_percent memory_percent disk_percent load_max memory_max disk_max].zip(values).to_h.merge(server_id: server_id, daily: true) })
        removed - days.size
      end
    end
  end
end
