# Where to start: the figures of the fleet and the servers with a problem.
class Assistant::Tools::FleetOverview < Assistant::Tool
  describe "fleet_overview", "Start here: how many servers there are by state and group, what is pending, and the servers that have a problem, the most serious first (20 at most: list_servers with a state gives them all). " \
                             "States: ok, warn (to watch), crit (critical), off (unreachable), unknown (never inventoried)."

  ORDER = { "off" => 0, "crit" => 1, "warn" => 2 }.freeze
  SHOWN = 20

  def answer
    servers = Server.includes(:inventory_snapshots, :server_groups).order(:name).to_a
    summary = FleetSummary.new(servers)
    troubled = servers.select { |server| ORDER.key?(server.health_state) || (reads?(:docker) && server.docker_status.in?(%w[warn crit])) }
                      .sort_by { |server| [ ORDER.fetch(server.health_state, 3), server.name.downcase ] }
    {
      servers: servers.size, states: servers.map(&:health_state).tally, groups: servers.flat_map { |server| server.server_groups.map(&:name) }.tally.sort.to_h,
      last_inventory_at: time(summary.last_inventory_at),
      security_updates: ({ pending: summary.security_updates, servers: summary.servers_with_security_updates } if reads?(:packages)),
      serious_fixable_vulnerabilities: (SidebarCounts.new.vulnerabilities&.value.to_i if reads?(:vulnerabilities)),
      unknown_ssh_keys: (unknown_keys(servers) if reads?(:ssh_access)),
      servers_with_problems: { total: troubled.size, shown: [ troubled.size, SHOWN ].min, servers: troubled.first(SHOWN).map { |server| row(server) } },
      url: link(routes.root_path)
    }
  end

  private

  def row(server) = { name: server.name, state: server.health_state, last_seen_at: (time(server.last_reachable_at) if server.health_state == "off"), **problems(server) }.compact

  def unknown_keys(servers)
    names = servers.to_h { |server| [ server.id, server.name ] }
    found = KeyInsights.new.orphans_by_server_id.filter_map { |id, keys| [ names[id], keys.size ] if names[id] && keys.any? }.sort_by { |name, count| [ -count, name ] }
    { servers: found.size, by_server: found.first(SHOWN).to_h }
  end
end
