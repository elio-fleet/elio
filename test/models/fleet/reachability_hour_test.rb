require "test_helper"

class ReachabilityHourTest < ActiveSupport::TestCase
  NOW = Time.utc(2026, 12, 20, 12, 30)

  def check(server, reachable, at) = ReachabilityHour.record!({ server => reachable }, at: at)

  test "the checks of an hour add up in one row" do
    ReachabilityHour.record!({ servers(:web) => true, servers(:db) => false }, at: NOW)
    check(servers(:web), false, NOW + 15.minutes)
    check(servers(:web), true, NOW + 45.minutes)

    assert_equal [ [ 2, 1 ], [ 1, 1 ] ], servers(:web).reachability_hours.order(:hour).pluck(:checks, :reached)
    assert_equal [ [ 1, 0 ] ], servers(:db).reachability_hours.pluck(:checks, :reached)
    assert_nothing_raised { ReachabilityHour.record!({}) }
  end

  test "the availability over a day and a month" do
    assert_empty ReachabilityHour.availability(servers(:web), now: NOW)

    check(servers(:web), false, NOW - 10.days)
    3.times { |index| check(servers(:web), true, NOW - index.hours) }
    day, month = ReachabilityHour.availability(servers(:web), now: NOW).values_at(:day, :month)
    assert_equal [ 100, 3 ], [ day.percent, day.checks ]
    assert_equal [ 75.0, 4 ], [ month.percent, month.checks ]
  end

  test "a failure never rounds up to 100" do
    assert_equal 99.99, ReachabilityHour::Availability.new(checks: 100_000, reached: 99_999).percent
    assert_equal 0.01, ReachabilityHour::Availability.new(checks: 100_000, reached: 1).percent
    assert_equal 0, ReachabilityHour::Availability.new(checks: 3, reached: 0).percent
  end

  test "older than a month: deleted every day" do
    check(servers(:web), true, 31.days.ago)
    check(servers(:web), true, 1.day.ago)
    Inventory::PurgeHealthSamplesJob.perform_now
    assert_equal 1, ReachabilityHour.count
  end

  test "deleted with its server" do
    check(servers(:web), true, NOW)
    servers(:web).destroy!
    assert_equal 0, ReachabilityHour.count
  end
end
