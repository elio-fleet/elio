# The response time of a probe at one synchronization, for its curve of the
# last 24 hours: Uptime Kuma's /metrics only gives the current value.
class UptimeKumaSample < ApplicationRecord
  KEPT = 2.days

  belongs_to :uptime_kuma_monitor

  def self.record!(at)
    where(recorded_at: ...(at - KEPT)).delete_all
    rows = UptimeKumaMonitor.where(status: 1).where.not(response_time_ms: nil).pluck(:id, :response_time_ms)
                            .map { |id, time| { uptime_kuma_monitor_id: id, recorded_at: at, response_time_ms: time } }
    insert_all!(rows) if rows.any?
  end

  # { monitor id => [ms, …] }, oldest first.
  def self.last_day(monitors)
    where(uptime_kuma_monitor_id: monitors.map(&:id), recorded_at: 24.hours.ago..).order(:recorded_at)
      .pluck(:uptime_kuma_monitor_id, :response_time_ms).group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end
end
