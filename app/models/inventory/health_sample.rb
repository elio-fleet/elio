# One point of a server's health history (load, memory and fullest disk, in
# percent), written at each health collection and kept as long as the settings
# say (AppSetting#health_retention_days, 30 days by default).
class Inventory::HealthSample < ApplicationRecord
  belongs_to :server

  scope :since, ->(time) { where(collected_at: time..).order(:collected_at) }

  # In batches: a shorter retention may delete months at once. Returns how many.
  def self.purge!(now: Time.current)
    where(collected_at: ...(now - AppSetting.current.health_retention_days.days)).in_batches.delete_all
  end
end
