require "test_helper"

class Inventory::ChartEventsTest < ActiveSupport::TestCase
  test "the reboots, at the time the server gives, and the deployments of the period" do
    now = Time.zone.parse("2026-11-15 12:00")
    travel_to(now - 1.hour) { Activity.record!(:server_rebooted, server: servers(:web), user: nil, booted_at: (now - 3.hours).iso8601) }
    travel_to(now - 2.hours) { Activity.record!(:coolify_deploy_failed, server: servers(:web), user: nil, application: "shop") }
    travel_to(now - 30.minutes) { Activity.record!(:server_rebooted, server: servers(:web), user: nil, booted_at: "?") }
    travel_to(now - 2.hours) { Activity.record!(:coolify_deployed, server: servers(:backup), user: nil, application: "other") }
    travel_to(now - 2.days) { Activity.record!(:coolify_deployed, server: servers(:web), user: nil, application: "old") }

    events = Inventory::ChartEvents.between(servers(:web), now - 24.hours, now)

    assert_equal [ [ :reboot, now - 3.hours ], [ :deploy_failed, now - 2.hours ], [ :reboot, now - 30.minutes ] ], events.map { |event| [ event.type, event.at ] }
    assert_match(/shop/, events.second.text)
  end
end
