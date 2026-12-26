# Runs every minute (config/recurring.yml): starts the enabled automations
# whose interval has elapsed. Automation#enqueue! sets last_run_at, so a slow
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
    alone { Inventory::HealthStatus.refresh_outdated! }
    alone { MutedProblem.expire! }
    alone { VulnerabilityFeed.alert_stale! }
    alone { Inventory::OsReleases.alert_ending! }
    Automation.all_kinds.select(&:due?).each { |automation| alone { automation.enqueue! } }
  end

  private

  # An error in one step is reported and does not stop the others: the
  # automations of the whole fleet depend on this job.
  def alone
    yield
  rescue StandardError => e
    Rails.error.report(e, context: { job: self.class.name })
  end
end
