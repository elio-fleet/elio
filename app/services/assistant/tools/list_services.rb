# The systemd units, in the order of the Services tab: failed, stopped
# although enabled at boot, active, then the others.
class Assistant::Tools::ListServices < Assistant::Tool
  STATES = %w[failed stopped active inactive].freeze

  describe "list_services", "The systemd units of a server, or of the whole fleet. Without a server, give a state or a search: there are hundreds of units per server.", category: "services",
           properties: { server: SERVER, group: GROUP, state: { type: "string", enum: STATES, description: "stopped: enabled at boot but not running." },
                         search: SEARCH.merge(description: "Part of the name or of the description of the unit."), page: PAGE }

  def answer(server: nil, group: nil, state: nil, search: nil, page: 1)
    servers = servers_in(server: server, group: group)
    units = servers.flat_map { |one| units_of(one, state) }
    units.select! { |_, _, unit| text_found?(search, unit["name"], unit["description"]) } if search
    units.sort_by!.with_index { |(kind, _, _), index| [ STATES.index(kind), index ] }
    { **paged(:units, units, page) { |kind, one, unit| shareable(row(kind, one, unit)) }, reading: coverage(servers, "services"),
      url: link(server ? routes.server_path(servers.sole) : routes.servers_path) }
  end

  private

  # [[state, server, unit]]
  def units_of(server, state)
    list = Inventory::ServiceUnits.new(server)
    { "failed" => :failed, "stopped" => :stopped, "active" => :active, "inactive" => :other_inactive }.flat_map do |kind, reader|
      state.nil? || state == kind ? list.public_send(reader).map { |unit| [ kind, server, unit ] } : []
    end
  end

  def row(kind, server, unit)
    { server: server.name, name: unit["name"], description: unit["description"], state: kind, detail: unit["sub"], at_boot: unit["enabled"], type: unit["type"],
      started_at: (unit["started_at"] if kind == "active"), stopped_at: (unit["stopped_at"] unless kind == "active"),
      failed_since: (unit["since"] if kind == "failed"), failed_while_booting: (unit["at_boot"] if kind == "failed") }.compact
  end
end
