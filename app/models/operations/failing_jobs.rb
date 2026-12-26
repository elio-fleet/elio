# Jobs that fail again and again (Solid Queue keeps the failed ones): a kind
# of job with FAILURES failures within WINDOW is logged and notified, once a
# day per kind while it goes on. Checked every 15 minutes (SweepStaleTasksJob).
# The jobs that deliver notifications have their own alert (NotificationChannel).
module FailingJobs
  FAILURES = 5
  WINDOW = 1.hour
  SILENCE = 1.day

  def self.alert!
    return unless JobWorkers.solid_queue?

    failures.each do |job, (count, error)|
      Activity.record!(:jobs_failing, user: nil, job: job, count: count, error: error) unless count < FAILURES || alerted?(job)
    end
  end

  # { class of the job => [failures within WINDOW, last error] }
  def self.failures
    recent = SolidQueue::FailedExecution.where(created_at: WINDOW.ago..).joins(:job).where.not(solid_queue_jobs: { queue_name: "notifications" })
    recent.group("solid_queue_jobs.class_name").count.to_h do |job, count|
      last = recent.where(solid_queue_jobs: { class_name: job }).order(:created_at).last
      [ job, [ count, "#{last.exception_class}: #{last.message}".truncate(200) ] ]
    end
  end

  def self.alerted?(job) = Activity.of_kind(:jobs_failing).where(created_at: SILENCE.ago..).exists?([ "data->>'job' = ?", job ])
  private_class_method :alerted?
end
