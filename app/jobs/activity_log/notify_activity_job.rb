# Sends an activity to every enabled channel subscribed to its kind. Each
# channel is delivered by its own job so one failing webhook does not block
# or repeat the others. Critical activities, and channels that do not group
# (group_minutes 0), are sent right away; the others, and everything for a
# failing channel, wait in the channel's batch of their kind (NotificationBatch),
# as do the events of one change made to many servers (Activity#together?).
# Nothing is sent about a problem the team set aside (MutedProblem).
class NotifyActivityJob < ApplicationJob
  queue_as :notifications
  queue_with_priority NOTIFICATIONS_PRIORITY

  discard_on ActiveJob::DeserializationError

  def perform(activity)
    return if MutedProblem.cover?(activity)

    NotificationChannel.subscribed_to(activity.kind).find_each do |channel|
      if !channel.backing_off? && !activity.together? && (activity.severity == :critical || channel.group_minutes.zero?)
        DeliverNotificationJob.perform_later(channel, activity)
      else
        NotificationBatch.add!(channel, activity)
      end
    end
  end
end
