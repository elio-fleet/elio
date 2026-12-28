# What `apt upgrade` would change, by package.
class Assistant::Tools::PendingUpdates < Assistant::Tool
  PACKAGES_PER_PAGE = 30

  describe "pending_updates", "The package updates waiting on the servers, security ones first. With a server, also the command that installs those of the page " \
                              "(for a human to run: Elio never runs it).", category: "packages",
           properties: { server: SERVER, group: GROUP, security_only: { type: "boolean" }, page: PAGE }

  def answer(server: nil, group: nil, security_only: false, page: 1)
    servers = servers_in(server: server, group: group)
    updates = Inventory::Package.upgradable.where(server: servers).where.not(manager: "docker")
    updates = updates.security if security_only
    packages = updates.includes(:server).group_by { |package| [ package.name, package.manager ] }.values
                      .sort_by { |list| [ list.any?(&:security) ? 0 : 1, list.first.name ] }
    result = paged(:updates, packages, page, per_page: PACKAGES_PER_PAGE) { |list| row(list) }
    { **result, servers_to_update: updates.distinct.count(:server_id), command: (command(servers.sole, packages, page) if server),
      reading: coverage(servers, "packages"), url: link(server ? routes.server_path(servers.sole) : routes.packages_path) }
  end

  private

  def row(list)
    { name: list.first.name, manager: list.first.manager, security: list.any?(&:security), reboot_needed: (true if list.any?(&:reboot?)),
      versions: list.group_by { |package| [ package.version, package.available_version ] }.map { |(from, to), same|
        { installed: from, available: to, server_count: same.size, **named(:servers, same.map(&:server).sort_by(&:name)) }
      } }.compact
  end

  def command(server, packages, page)
    names = Paginator.new(packages, page: page, per_page: PACKAGES_PER_PAGE).records.map(&:first).select { |package| package.manager == "dpkg" }.map(&:name)
    Vulnerabilities::FixCommands.upgrade_command(server, names) if names.any?
  end
end
