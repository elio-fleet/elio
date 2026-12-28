# "Which servers run backup.sh?", "Which timers failed last night?"
class Assistant::Tools::ListScheduledTasks < Assistant::Tool
  STATES = %w[failed late].freeze

  describe "list_scheduled_tasks", "The scheduled tasks of the servers: systemd timers (with their last and next run, and whether it failed), cron lines and scripts of /etc/cron.*. " \
                                   "Cron keeps no result: only timers can be failed or late.", category: "services",
           properties: { server: SERVER, group: GROUP, state: { type: "string", enum: STATES },
                         search: SEARCH.merge(description: "Part of the command, the name, the user or the file."), page: PAGE }

  def answer(server: nil, group: nil, state: nil, search: nil, page: 1)
    servers = servers_in(server: server, group: group)
    tasks = servers.flat_map { |one| Inventory::ScheduledTask.of(one) }
    tasks.select!(&:"#{state}?") if state
    tasks.select! { |task| text_found?(search, task.name, task.command, task.source, task.user, task.timer&.dig("unit")) } if search
    { **paged(:tasks, tasks.sort_by(&:sort_key), page) { |task| shareable(row(task)) }, reading: coverage(servers, "scheduled_tasks"),
      **named(:servers_with_unreadable_user_crontabs, servers.select { |one| one.inventory("scheduled_tasks")&.data&.dig("user_crontabs") == "unreadable" }),
      url: link(routes.scheduled_tasks_path) }
  end

  private

  def row(task)
    { server: task.server.name, kind: task.kind, name: task.name, command: (task.command if task.kind == "cron"), description: (task.command if task.kind == "timer"),
      source: task.source, user: task.user, schedule: schedules(task), when: words(task), **(task.timer ? run(task.timer) : {}) }.compact
  end

  def schedules(task) = task.timer ? Array(task.timer["schedules"]) : task.schedule

  # The same in words: "every day at 03:00".
  def words(task)
    return if task.kind == "periodic"
    return Inventory::CronSchedule.cron(task.schedule).text unless task.timer

    schedules(task).map { |schedule| Inventory::CronSchedule.timer(schedule).text }.join(" · ").presence
  end

  def run(timer)
    { state: timer["failed"] ? "failed" : timer["late"] ? "late" : timer["active"], last_run_at: timer["last_at"], next_run_at: timer["next_at"],
      last_result: timer["result"], exit_status: timer["exit_status"] }
  end
end
