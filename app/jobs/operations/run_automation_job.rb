# Runs an automation, followed by its BackgroundTask when there is one (the
# quiet automations, every 15 minutes, have none).
class RunAutomationJob < ApplicationJob
  # With the jobs of the same kind (Automation::Definition#queue).
  queue_as { arguments.first.definition.queue }
  queue_with_priority { QUEUES.fetch(arguments.first.definition.queue) }

  discard_on ActiveJob::DeserializationError

  def perform(automation, task = nil)
    task&.start!
    automation.run!(task: task) # also writes the result on the task
  rescue StandardError => e
    task&.fail!(I18n.t("run_automation_job.internal_error", class: e.class))
    raise
  end
end
