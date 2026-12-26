# The servers the runs handle at this moment, and those that wait for their
# turn (the top of the runs page).
class RunningNow
  SHOWN = 8

  def running = @running ||= of("running").includes(:task, :server).order(:started_at, :id).limit(SHOWN).to_a
  def waiting = @waiting ||= of("queued").order(:id).limit(SHOWN).to_a
  def running_count = @running_count ||= of("running").count
  def waiting_count = @waiting_count ||= of("queued").count
  def any? = running_count.positive? || waiting_count.positive?

  private

  def of(status) = BackgroundTaskItem.where(status: status)
end
