# Among activities about to leave a channel, those there is no point in telling
# anymore: a problem that ended while it waited, and the end of a problem the
# channel was never told about. Only for the problems whose end is an event of
# its own (ENDINGS); a security event is always sent. The journal keeps all.
class NotificationBatch::Outdated
  ENDINGS = {
    "server_unreachable" => "server_back_online", "health_warning" => "health_recovered", "health_critical" => "health_recovered",
    "docker_warning" => "docker_recovered", "docker_critical" => "docker_recovered", "service_failed" => "service_recovered",
    "container_stopped" => "container_started", "monitor_down" => "monitor_up"
  }.freeze

  # What the event is about on its server, besides the server itself.
  SUBJECTS = %w[service container monitor monitors].freeze

  def self.names(activity) = activity.data.values_at(*SUBJECTS).flatten.compact

  def initialize(channel)
    @channel = channel
  end

  def among(activities) = activities.select { |activity| ended?(activity) || end_of_untold?(activity) }

  private

  # Everything it names has ended since.
  def ended?(activity)
    ending = ENDINGS[activity.kind] or return false
    ends = same_server(activity, ending).where("activities.id > ?", activity.id)
    names = self.class.names(activity)
    names.empty? ? ends.exists? : (names - ends.flat_map { |other| self.class.names(other) }).empty?
  end

  # The end of problems that all waited here and did not leave (or will not).
  def end_of_untold?(activity)
    problems = ENDINGS.filter_map { |problem, ending| problem if ending == activity.kind }
    return false if problems.empty?

    before = ->(kinds) { same_server(activity, kinds).where("activities.id < ?", activity.id).order(:id).select { |other| same_subject?(activity, other) } }
    last_end = before.call(activity.kind).last&.id.to_i
    ids = before.call(problems).map(&:id).select { |id| id > last_end }
    ids.any? && (ids - untold).empty?
  end

  def untold
    @untold ||= @channel.notification_batches.pluck(:delivered_at, :failed_at, :activity_ids, :dropped_activity_ids).flat_map do |delivered_at, failed_at, ids, dropped|
      delivered_at || failed_at ? dropped : ids
    end
  end

  def same_server(activity, kinds) = Activity.where(server_id: activity.server_id, kind: kinds)

  def same_subject?(activity, other)
    names = self.class.names(activity)
    names.empty? || names.intersect?(self.class.names(other))
  end
end
