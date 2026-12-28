# Every day (config/recurring.yml): forgets the activities older than the
# retention of the settings (AppSetting#activity_days; 0 = keep everything),
# the critical ones after their own: the log does not grow forever and
# personal data (authors' emails) is not kept longer than needed. The calls of
# the AI assistants go with the ordinary activities.
class PurgeActivitiesJob < ApplicationJob
  queue_as :default

  def perform
    setting = AppSetting.current
    critical = Activity.at_least(:critical)
    purge(Activity.where.not(kind: Activity.kinds_where { |kind| kind.severity == :critical }), setting.activity_days)
    purge(critical, setting.critical_activity_days)
    purge(AssistantCall.all, setting.activity_days)
  end

  private

  def purge(records, days)
    records.where(created_at: ...days.days.ago).in_batches.delete_all if days.positive?
  end
end
