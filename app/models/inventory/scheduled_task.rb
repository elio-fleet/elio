# A scheduled task of a server (Inventory::Collectors::ScheduledTasks): a
# systemd timer, a cron line or a script of /etc/cron.<period>, for the
# scheduled tasks page and the AI assistants.
#
#   Inventory::ScheduledTask.of(server).select(&:failed?)
Inventory::ScheduledTask = Data.define(:server, :kind, :name, :schedule, :command, :source, :user, :timer) do
  def self.of(server)
    data = server.inventory("scheduled_tasks")&.data || {}
    Array(data["timers"]).map { |timer| new(server, "timer", timer["name"], nil, timer["description"], timer["unit"], nil, timer) } +
      Array(data["cron"]).map { |task| new(server, "cron", nil, task["schedule"], task["command"], task["source"], task["user"], nil) } +
      Array(data["periodic"]).map { |task| new(server, "periodic", task["name"], task["period"], nil, "/etc/cron.#{task["period"]}", "root", nil) }
  end

  def failed? = timer&.dig("failed") == true
  def late? = timer&.dig("late") == true && !failed?

  # Problems first, then by server.
  def sort_key = [ failed? ? 0 : late? ? 1 : 2, server.name.downcase, kind, name.to_s ]

  def matches?(query)
    needle = query.downcase
    [ name, command, source, user, timer&.dig("unit") ].compact.any? { |value| value.downcase.include?(needle) }
  end
end
