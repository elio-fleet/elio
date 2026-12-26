# How many of the scheduled checks of the SSH port (automation servers_ping)
# a server answered in an hour: its availability over a day or a month. One
# row per hour rather than per check: 720 per server at most. The checks asked
# for by hand do not count (someone who retries a failing server would weigh on it).
class ReachabilityHour < ApplicationRecord
  KEPT = 30.days
  WINDOWS = { day: 24.hours, month: KEPT }.freeze

  Availability = Data.define(:checks, :reached) do
    # Never 100 while a check failed, nor 0 while one passed.
    def percent
      value = (100.0 * reached / checks).round(2)
      value.clamp(reached.zero? ? 0 : 0.01, reached == checks ? 100 : 99.99)
    end
  end

  belongs_to :server

  # `results`: { server => reachable }, from Servers::Ping.check_all!.
  def self.record!(results, at: Time.current)
    return if results.empty?

    hour = at.utc.beginning_of_hour
    upsert_all(results.map { |server, reachable| { server_id: server.id, hour: hour, checks: 1, reached: reachable ? 1 : 0 } }, unique_by: %i[server_id hour],
               on_duplicate: Arel.sql("checks = reachability_hours.checks + 1, reached = reachability_hours.reached + excluded.reached"))
  end

  # { day: Availability, month: Availability } of a server, without the windows that have no check.
  def self.availability(server, now: Time.current)
    WINDOWS.filter_map do |window, duration|
      checks, reached = where(server: server, hour: (now - duration).utc.beginning_of_hour..).pick(Arel.sql("sum(checks)"), Arel.sql("sum(reached)"))
      [ window, Availability.new(checks: checks, reached: reached) ] if checks
    end.to_h
  end

  def self.purge!(now: Time.current) = where(hour: ...(now - KEPT)).delete_all
end
