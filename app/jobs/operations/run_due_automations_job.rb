# Runs every minute (config/recurring.yml): starts the enabled automations
# whose interval has elapsed. last_run_at is set before enqueuing so a slow
# run is not started twice by the next tick. The automations are created on
# the first tick (Automation.all_kinds), so the ones enabled by default run on
# a new installation without visiting the settings. After an upgrade, it
# first computes the health of the servers again if its rules changed
# (Inventory::HealthStatus.refresh_outdated!). It takes back the problems seen
# until now (MutedProblem.expire!). It also reports the vulnerability feeds
# left out of date (VulnerabilityFeed.alert_stale!) and the systems whose
# support ends soon (Inventory::OsReleases.alert_ending!).
class RunDueAutomationsJob < ApplicationJob
  queue_as :default

  def perform
    Inventory::HealthStatus.refresh_outdated!
    MutedProblem.expire!
    VulnerabilityFeed.alert_stale!
    Inventory::OsReleases.alert_ending!
    Automation.all_kinds.select(&:due?).each do |automation|
      automation.update!(last_run_at: Time.current)
      automation.enqueue!
    end
  end
end
