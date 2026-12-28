# What a server exposes and what filters it, as its Firewall tab.
class Assistant::Tools::ServerFirewall < Assistant::Tool
  describe "server_firewall", "What one server exposes and what filters it: listening ports, firewall and its rules, expected ports, addresses allowed to SSH, OVHcloud network firewall, " \
                              "and the ufw rules Elio suggests (for a human to run: Elio never applies them). " \
                              "elio_not_in_ssh_allowed_from: the addresses allowed to SSH leave out the one Elio connects from; the suggested rules add it, so they keep its access. " \
                              "A port of scope public listens on every interface or on a public address: a router or another firewall may still stand between it and the Internet. " \
                              "Per port, firewall is: allowed, blocked, open (nothing filters it), docker (published by Docker, which bypasses the firewall), " \
                              "docker_user (published by Docker, its DOCKER-USER chain may filter it) or unknown (not readable).", category: "firewall",
           properties: { server: SERVER }, required: [ :server ]

  def answer(server:)
    server = find_server(server)
    overview = FirewallOverview.new(server)
    analysis = overview.analysis
    shareable({ server: server.name, reading: reading(analysis.snapshot), **(analysis.collected? ? own(server, analysis) : {}), **(reads?(:extensions) ? ovh(overview) : {}) })
      .merge(url: link(routes.server_path(server)))
  end

  private

  def own(server, analysis)
    firewall = analysis.firewall
    {
      ports: analysis.ports.map { |port|
        { port: port.key, scope: port.scope, listens_on: port.addresses, process: port.process, unit: (port.unit if reads?(:services)),
          container: (port.container if reads?(:docker)), firewall: port.firewall.to_s, unexpected: (true if port.unexpected) }.compact
      },
      expected_ports: analysis.expected_ports_text.presence,
      firewall: { summary: analysis.firewall_label, tool: firewall["tool"], active: firewall["active"], default_incoming: firewall["default_incoming"], allowed: firewall["allowed"],
                  docker_user_rules: analysis.docker_user_rules, ipv6_not_filtered: (true if analysis.ipv6_open?) }.compact,
      ssh_allowed_from: server.ssh_sources.map { |source| { name: source.name, address: source.cidr } },
      suggested_ufw_rules: suggested_rules(analysis), elio_not_in_ssh_allowed_from: (true if analysis.elio_locked_out?)
    }.compact
  end

  # The comments of the rules name the containers.
  def suggested_rules(analysis)
    rules = analysis.suggested_ufw_rules
    return rules if reads?(:docker)

    rules.lines.grep_v(/#{Regexp.union(analysis.ports.filter_map(&:container))}/).join
  end

  def ovh(overview)
    return {} unless overview.ovh_blocks.any?

    { ovh_network_firewalls: overview.ovh_firewalls.map { |firewall| { ip: firewall.ip, enabled: firewall.enabled, rules: firewall.sorted_rules } },
      ovh_firewall_not_read: overview.unread_ovh_blocks.map(&:name).presence,
      ports_reachable_in_ipv6_past_ovh: overview.ipv6_bypassing_ovh.map(&:key).presence }.compact
  end
end
