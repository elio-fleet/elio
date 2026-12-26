require "test_helper"

class Inventory::HealthHistoryTest < ActiveSupport::TestCase
  setup do
    @server = servers(:web)
    @now = Time.zone.parse("2026-11-15 12:00")
  end

  def sample(at, load:, memory: 50, disk: 40)
    @server.health_samples.create!(collected_at: at, load_percent: load, memory_percent: memory, disk_percent: disk)
  end

  test "24 hours by default, one point per 5 minutes at its last measure" do
    sample(@now - 2.minutes, load: 10)
    sample(@now - 1.minute, load: 30)
    sample(@now - 3.hours, load: 50)
    sample(@now - 25.hours, load: 99)

    history = Inventory::HealthHistory.new(@server, now: @now)

    assert_equal "24h", history.period.key
    assert_equal @now - 24.hours, history.from
    assert_equal [ [ @now - 3.hours, 50.0, 50.0, 40.0 ], [ @now - 1.minute, 20.0, 50.0, 40.0 ] ], history.points.map { |point| point.first(4) }
  end

  test "30 days in 6-hour buckets; an unknown period falls back to 24 hours" do
    sample(Time.utc(2026, 10, 26, 1), load: 10, disk: nil) # buckets start at 0, 6, 12 and 18 h UTC
    sample(Time.utc(2026, 10, 26, 2), load: 20, disk: 60)
    sample(@now - 31.days, load: 99)

    points = Inventory::HealthHistory.new(@server, period: "30d", now: @now).points

    assert_equal 1, points.size
    assert_equal [ 15.0, 50.0, 60.0 ], points.first[1..3]
    assert_equal "24h", Inventory::HealthHistory.new(@server, period: "1y").period.key
    AppSetting.current.update!(health_retention_days: 365)
    assert_equal "1y", Inventory::HealthHistory.new(@server, period: "1y").period.key, "once a year is kept"
  end

  test "a 7-day history of a minute-by-minute server stays at most one point per hour" do
    rows = (0...(7 * 24 * 60)).step(10).map { |minutes| { server_id: @server.id, collected_at: @now - minutes.minutes, load_percent: 1, memory_percent: 1, disk_percent: 1 } }
    Inventory::HealthSample.insert_all(rows)

    assert_operator Inventory::HealthHistory.new(@server, period: "7d", now: @now).points.size, :<=, 7 * 24 + 1
  end

  test "past 30 days, each day becomes one row with its averages and maxima, once" do
    AppSetting.current.update!(health_retention_days: 365)
    old = Time.utc(2026, 9, 10)
    [ 10, 20, 90 ].each_with_index { |load, i| sample(old + i.hours, load: load, disk: nil) }
    sample(old + 1.day, load: 5)
    sample(@now - 29.days, load: 7)
    servers(:backup).health_samples.create!(collected_at: old, load_percent: 1)

    assert_equal 2, Inventory::HealthSample.roll_up!(now: @now)
    assert_equal 0, Inventory::HealthSample.roll_up!(now: @now)

    day = @server.health_samples.order(:collected_at).first
    assert_equal [ true, old + 2.hours, 40.0, 90.0, nil, nil ], [ day.daily, day.collected_at, day.load_percent, day.load_max, day.disk_percent, day.disk_max ]
    assert_equal [ false ], @server.health_samples.where(collected_at: (@now - 30.days)..).pluck(:daily)
  end

  test "over 90 days and a year, a point per day with its maximum, before and after the roll-up" do
    AppSetting.current.update!(health_retention_days: 365)
    [ 40, 5 ].each { |days| [ 10, 30 ].each_with_index { |load, i| sample((@now - days.days).utc.beginning_of_day + i.hours, load: load) } }
    expected = [ [ 20.0, 30.0 ], [ 20.0, 30.0 ] ]

    assert_equal expected, Inventory::HealthHistory.new(@server, period: "90d", now: @now).series(:load).map { |point| point.drop(1) }
    Inventory::HealthSample.roll_up!(now: @now)
    assert_equal expected, Inventory::HealthHistory.new(@server, period: "1y", now: @now).series(:load).map { |point| point.drop(1) }
    assert_nil Inventory::HealthHistory.new(@server, period: "30d", now: @now).series(:load).first.last, "no maximum for shorter periods"
  end
end
