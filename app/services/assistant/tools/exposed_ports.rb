# The public ports of the whole fleet, as the Ports page.
class Assistant::Tools::ExposedPorts < Assistant::Tool
  SHOW = %w[unfiltered unexpected].freeze

  describe "exposed_ports", "The ports that the servers of the fleet expose, the unexpected and unfiltered ones first: listening on every interface or on a public address " \
                            "(a router or another firewall may still stand between them and the Internet). `firewall` is about the firewall of the server itself, as in server_firewall: allowed, blocked, " \
                            "open (nothing filters it), docker (published by Docker, which bypasses the firewall), docker_user or unknown (not readable). " \
                            "`ovh_network_firewall` tells what the OVHcloud firewall in front of the server does, per IP address.", category: "firewall",
           properties: { group: GROUP, port: { type: "integer", minimum: 1, maximum: 65_535 },
                         show: { type: "string", enum: SHOW, description: "unfiltered: the server's own firewall does not filter it (open or docker); unexpected: not in the ports expected by its groups or itself." }, page: PAGE }

  def answer(group: nil, port: nil, show: nil, page: 1)
    servers = servers_in(group: group)
    rows = Inventory::PortAnalysis.exposed(servers.map { |server| Inventory::PortAnalysis.new(server) }, port: port)
    rows.select! { |_, entry| show == "unfiltered" ? entry.unfiltered? : entry.unexpected } if show
    { **paged(:ports, rows, page) { |server, entry| shareable(row(server, entry)) }, reading: coverage(servers, "ports"), url: link(routes.ports_path) }
  end

  private

  def row(server, port)
    { server: server.name, port: port.key, listens_on: port.addresses, process: port.process, container: (port.container if reads?(:docker)), firewall: port.firewall,
      unexpected: (true if port.unexpected), ovh_network_firewall: (ovh(server, port) if reads?(:extensions)) }.compact
  end

  def ovh(server, port)
    overview = (@overviews ||= {})[server.id] ||= FirewallOverview.new(server)
    overview.ovh_firewalls.map { |firewall| { ip: firewall.ip, verdict: { permit: "allowed", deny: "blocked", restricted: "some sources only", not_covered: "IPv6 not covered" }.fetch(overview.ovh_verdict(firewall, port), "off") } }.presence
  end
end
