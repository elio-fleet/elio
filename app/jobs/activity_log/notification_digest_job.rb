# Every hour (config/recurring.yml): sends yesterday's digest to the enabled
# channels that asked for it and whose hour has come (NotificationChannel#digest_due?),
# each by its own job, in the time zone of the channel.
class NotificationDigestJob < ApplicationJob
  queue_as :notifications
  queue_with_priority NOTIFICATIONS_PRIORITY

  retry_on Notifications::DeliveryError, wait: :polynomially_longer, attempts: 5 do |job, error|
    job.arguments.first&.record_delivery!(error: error.message)
  end

  def perform(channel = nil)
    return NotificationChannel.enabled.where(daily_digest: true).select(&:digest_due?).each { |due| self.class.perform_later(due) } unless channel
    return unless channel.enabled? && channel.daily_digest?

    Time.use_zone(channel.digest_zone) { deliver(channel, NotificationDigest.new) }
  rescue Notifications::DeliveryError => e
    channel.record_delivery!(error: e.message)
    raise
  end

  private

  def deliver(channel, digest)
    # Nothing to say: done for today, without a delivery.
    return channel.update_columns(last_digest_at: Time.current) if channel.digest_skip_quiet? && digest.quiet?

    channel.in_language { channel.notifier.deliver_digest(channel, digest) }
    channel.update_columns(last_digest_at: Time.current)
    channel.record_delivery!
  end
end
