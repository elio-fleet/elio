# Deletes the health history older than the retention of the settings (daily).
class Inventory::PurgeHealthSamplesJob < ApplicationJob
  queue_as :default

  def perform = Inventory::HealthSample.purge!
end
