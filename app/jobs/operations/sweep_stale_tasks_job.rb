# Every 15 minutes (config/recurring.yml): finishes the tasks whose job no
# longer exists (StaleTasks), and reports the jobs failing in a loop
# (FailingJobs). Only with Solid Queue, the only adapter whose
# jobs can be looked up.
class SweepStaleTasksJob < ApplicationJob
  queue_as :default

  def perform
    return unless ActiveJob::Base.queue_adapter.is_a?(ActiveJob::QueueAdapters::SolidQueueAdapter)

    StaleTasks.call
    FailingJobs.alert!
  end
end
