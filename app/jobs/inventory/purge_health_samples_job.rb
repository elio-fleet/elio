# Deletes the health history older than the retention of the settings and sums
# up the days past the detailed history; deletes the old checks of the SSH port (daily).
class Inventory::PurgeHealthSamplesJob < ApplicationJob
  queue_as :default

  def perform
    Inventory::HealthSample.purge!
    Inventory::HealthSample.roll_up!
    ReachabilityHour.purge!
  end
end
