# What waits and runs in each queue of Solid Queue (ApplicationJob::QUEUES),
# for the settings of the automations. Labels: job_queues.<name>.label|description.
module JobQueues
  State = Data.define(:name, :waiting, :running, :waiting_since) do
    def label = I18n.t("job_queues.#{name}.label")
    def description = I18n.t("job_queues.#{name}.description")
  end

  # In their order of priority; without counts (nil) when they cannot be known.
  def self.states
    waiting, since, running = counts
    ApplicationJob::QUEUES.keys.map do |name|
      State.new(name: name, waiting: waiting && waiting.fetch(name, 0), running: running && running.fetch(name, 0), waiting_since: since && since[name])
    end
  end

  def self.counts
    return unless JobWorkers.solid_queue?

    ready = SolidQueue::ReadyExecution.group(:queue_name)
    [ ready.count, ready.minimum(:created_at), SolidQueue::ClaimedExecution.joins(:job).group("solid_queue_jobs.queue_name").count ]
  rescue ActiveRecord::ActiveRecordError
    nil
  end
end
