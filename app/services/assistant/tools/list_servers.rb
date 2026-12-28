# The servers, filtered like the fleet page.
class Assistant::Tools::ListServers < Assistant::Tool
  STATES = %w[ok warn crit off unknown].freeze

  describe "list_servers", "The servers of the fleet with their state, system, groups and main figures. Filters add up.",
           properties: { state: { type: "string", enum: STATES, description: "off: unreachable." }, group: { type: "string", description: "Name of a group." },
                         system: { type: "string", description: "Part of the name of the system, e.g. “debian 12”." },
                         search: { type: "string", description: "Part of the name (and of the addresses and host names when they are shared)." }, page: PAGE }

  def answer(state: nil, group: nil, system: nil, search: nil, page: 1)
    servers = (group ? Server.in_group(find_group(group)) : Server.all).order(:name).includes(:inventory_snapshots, :server_groups, :dns_records).to_a
    servers.select! { |server| server.health_state == state } if state
    servers.select! { |server| system.downcase.split.all? { |word| server.os_name.to_s.downcase.include?(word) } } if system
    servers.select! { |server| found?(server, search) } if search
    { **paged(:servers, servers, page) { |server| row(server) }, url: link(routes.servers_path) }
  end

  private

  # Without the addresses, a search must not confirm one either.
  def found?(server, search)
    reads?(:addresses) ? server.matches_search?(search) : search.downcase.split.all? { |word| server.name.downcase.include?(word) }
  end

  def row(server)
    health = server.inventory(:health)&.data || {}
    {
      name: server.name, state: server.health_state, groups: server.server_groups.map(&:name), system: server.os_name,
      docker_state: (server.docker_status if reads?(:docker)), addresses: (server.addresses if reads?(:addresses)), hostname: (server.hostname if reads?(:addresses)),
      load_percent: health["load_percent"], memory_percent: health.dig("memory", "used_percent"), fullest_disk_percent: health["disk_max_percent"],
      reboot_required: health["reboot_required"], updates: (health["updates"] if reads?(:packages)), inventoried_at: time(server.inventoried_at)
    }.compact
  end
end
