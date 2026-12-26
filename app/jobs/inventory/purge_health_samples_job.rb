# Deletes the health history older than the retention of the settings, and the
# old checks of the SSH port (daily).
class Inventory::PurgeHealthSamplesJob < ApplicationJob
  queue_as :default

  def perform
    Inventory::HealthSample.purge!
    ReachabilityHour.purge!
  end
end
