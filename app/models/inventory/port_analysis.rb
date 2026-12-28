# What a server exposes, from its last inventory: the listening ports (ports
# category) merged with the ports published by Docker containers (services
# category, they may not show in ss), the firewall state, the ports expected
# by its groups and by itself, and the ufw rules to copy. Elio never applies them.
class Inventory::PortAnalysis
  # firewall: allowed (rule found), blocked (default deny, no rule), open (no
  # filtering firewall), docker (published by Docker, which bypasses the
  # firewall), docker_user (published by Docker, with rules in its
  # DOCKER-USER chain that may filter it) or unknown (firewall not readable).
  Port = Data.define(:port, :proto, :addresses, :scope, :process, :unit, :container, :firewall, :unexpected) do
    def key = "#{port}/#{proto}"
    def public? = scope == "public"

    # The firewall of the server does not filter it.
    def unfiltered? = firewall.in?(%w[open docker])

    # Listens in IPv6 and not in IPv4 ("*" and "0.0.0.0" are not IPv6 addresses).
    def ipv6_only? = addresses.any? && addresses.all? { |address| address.include?(":") && !address.include?(".") }
  end

  RULE = %r{\A(\d+(?:[:,]\d+)*)(?:/(tcp|udp))?\z}

  # [[server, public port]] of several analyses, the unexpected then the unfiltered ones first.
  def self.exposed(analyses, port: nil)
    rows = analyses.flat_map { |analysis| analysis.public_ports.map { |entry| [ analysis.server, entry ] } }
    rows.select! { |_, entry| entry.port == port } if port
    rows.sort_by { |server, entry| [ entry.unexpected ? 0 : 1, entry.unfiltered? ? 0 : 1, entry.port, server.name ] }
  end

  attr_reader :server, :firewall

  def initialize(server)
    @server = server
    @snapshot = server.inventory("ports")
    @firewall = @snapshot&.collected? ? (@snapshot.data["firewall"] || {}) : {}
  end

  def collected? = @snapshot&.collected? || false

  def snapshot = @snapshot

  # The lists of its groups plus its own (Server#expected_ports).
  def expected_ports
    @expected_ports ||= [ *server.server_groups.filter_map(&:expected_port_list), server.expected_port_list ].compact
  end

  # "22/tcp, 443/tcp · 8081/tcp": these lists as they are checked, for the summary.
  def expected_ports_text = expected_ports.map(&:to_s).compact_blank.join(" · ")

  def ports
    @ports ||= begin
      entries = listening.group_by { |entry| [ entry["port"], entry["proto"] ] }
      published.each { |(port, proto), container| entries[[ port, proto ]] ||= [ { "port" => port, "proto" => proto, "address" => container[:address], "process" => "dockerd" } ] }
      entries.map { |(port, proto), group| build(port, proto, group, published[[ port, proto ]]) }
             .sort_by { |entry| [ { "public" => 0, "private" => 1, "local" => 2 }.fetch(entry.scope, 3), entry.port, entry.proto ] }
    end
  end

  def public_ports = ports.select(&:public?)

  def unexpected_ports = ports.select(&:unexpected)

  def firewall_active? = firewall["active"] == true

  # Rules of Docker's DOCKER-USER chain (empty: Docker's published ports are
  # filtered by nothing), nil without Docker or with an older inventory.
  def docker_user_rules = firewall["docker_user"]

  # The firewall filters IPv4 only: IPv6 reaches every listening port.
  def ipv6_open? = firewall_active? && firewall["ipv6_open"] == true

  # The allow rules by family: { nil (both) => [...], "ipv4" => [...], "ipv6" => [...] }.
  def rules_by_family
    Array(firewall["allowed"]).group_by { |rule| rule["family"] }.sort_by { |family, _rules| [ nil, "ipv4", "ipv6" ].index(family) || 3 }.to_h
  end

  def firewall_label
    case firewall["tool"]
    when "ufw", "firewalld", "nftables", "iptables"
      tool = firewall["tool"]
      firewall_active? ? I18n.t(firewall["default_incoming"] == "deny" ? "inventory.port_analysis.active_deny" : "inventory.port_analysis.active_allow", tool: tool) : I18n.t("inventory.port_analysis.inactive", tool: tool)
    when "none" then I18n.t("inventory.port_analysis.no_firewall")
    else I18n.t("inventory.port_analysis.unknown_firewall")
    end
  end

  # Without expected ports for the groups of the server, only these public
  # ports get an allow rule; the others stay commented: never a database or
  # an exporter opened to the whole Internet by default.
  DEFAULT_ALLOWED = [ [ 80, "tcp" ], [ 443, "tcp" ] ].freeze

  # The most ports ufw takes in one rule.
  MAX_PORTS_PER_RULE = 15

  # Commands to copy, SSH first so the session is not cut. When the incoming
  # IPv6 is blocked (Server#ufw_ipv6_policy), the ports are allowed from IPv4
  # only: the default policy then denies every IPv6 connection, except to the
  # ports kept open in it (an SSH source in IPv6 stays allowed). The ports of
  # one service make one rule. Never IPV6=no in /etc/default/ufw: ufw
  # would stop managing IPv6 and leave it open.
  def suggested_ufw_rules(ipv6: server.ufw_ipv6_policy)
    @ipv6 = ipv6
    ssh_port = server.port
    lines = [ I18n.t("inventory.port_analysis.header", server_name: server.name),
              *(I18n.t("inventory.port_analysis.ipv6_blocked") if ipv6.blocked),
              *(I18n.t("inventory.port_analysis.no_expected_ports") if expected_ports.empty?),
              "sudo ufw default deny incoming", "sudo ufw default allow outgoing", *ssh_rules(ssh_port) ]
    allowed = filterable_ports.reject(&:container).select { |entry| expected?(entry) && !(entry.ipv6_only? && ipv4_only?(entry.port, entry.proto)) }.group_by { |entry| [ comment_for(entry), entry.proto, ipv4_only?(entry.port, entry.proto) ] }
    filterable_ports.each do |entry|
      label = comment_for(entry)
      lines << if entry.container
        [ I18n.t("inventory.port_analysis.docker", key: entry.key, container: container_label(entry.container)), *docker_drop_rule(entry) ].join("\n")
      elsif entry.unexpected
        I18n.t("inventory.port_analysis.unexpected", key: entry.key, label: label)
      elsif expected?(entry) && entry.ipv6_only? && ipv4_only?(entry.port, entry.proto)
        I18n.t("inventory.port_analysis.ipv6_only", key: entry.key, label: label)
      elsif expected?(entry)
        together = allowed.delete([ label, entry.proto, ipv4_only?(entry.port, entry.proto) ]) or next
        together.each_slice(MAX_PORTS_PER_RULE).map { |entries| allow_rule(entries.map(&:port), entry.proto, label) }
      else
        [ I18n.t("inventory.port_analysis.not_expected", key: entry.key, label: label), "# #{allow_rule(entry.port, entry.proto, label)}" ].join("\n")
      end
    end
    ports.select { |entry| entry.scope == "private" }.each do |entry|
      lines << I18n.t("inventory.port_analysis.private", key: entry.key, comment_for: (comment_for(entry)), addresses_join: (entry.addresses.join(", ")))
    end
    lines << "sudo ufw enable"
    lines.join("\n")
  end

  # What the suggested rules would change for the public ports, SSH aside:
  # { open: still reachable, closed: no longer, docker: published by Docker, not filtered by ufw }.
  def suggestion_effect
    docker, others = filterable_ports.partition(&:container)
    open, closed = others.partition { |entry| expected?(entry) }
    { open: open, closed: closed, docker: docker }
  end

  # The address the server sees Elio come from (network inventory), nil when not known yet.
  def elio_address = server.inventory("network")&.data&.dig("elio_address")

  # The SSH sources chosen for this server leave Elio out: applied as they are, they would cut its access.
  def elio_locked_out?
    sources = server.ssh_sources
    elio_address.present? && sources.any? && sources.none? { |source| source.covers?(elio_address) }
  end

  private

  def filterable_ports = public_ports.reject { |entry| entry.port == server.port && entry.proto == "tcp" }

  # Without expected ports, only DEFAULT_ALLOWED.
  def expected?(entry) = expected_ports.empty? ? DEFAULT_ALLOWED.include?([ entry.port, entry.proto ]) : !entry.unexpected

  # A port published by Docker that is not expected: how to close it in the
  # DOCKER-USER chain, for what comes in by the interface of the default
  # route. Matched on the port asked for (ctorigdstport): in this chain the
  # destination is already the container's.
  def docker_drop_rule(entry)
    return if expected?(entry)

    routes = Array(server.inventory("network")&.data&.dig("routes"))
    interface = routes.find { |route| route["destination"] == "default" && route["family"] == "ipv4" }&.dig("interface")
    return unless interface.to_s.match?(/\A[\w.@-]+\z/)

    [ I18n.t("inventory.port_analysis.docker_drop", interface: interface),
      "# sudo iptables -I DOCKER-USER -i #{interface} -p #{entry.proto} -m conntrack --ctorigdstport #{entry.port} --ctdir ORIGINAL -j DROP" ]
  end

  def listening = collected? ? Array(@snapshot.data["listening"]) : []

  # { [port, proto] => { name:, address: } } from the containers' published
  # ports: the "docker ps" text of the services inventory, completed by the
  # docker inventory (ports with their exposure) when it has them.
  def published
    @published ||= begin
      services = server.inventory("services")
      containers = services&.collected? ? Array(services.data["containers"]) : []
      result = containers.each_with_object({}) do |container, ports|
        next unless container["state"] == "running"

        container["ports"].to_s.scan(%r{(?:(\[?[\d.:a-f]*\]?):)?(\d+)->\d+/(tcp|udp)}).each do |address, port, proto|
          ports[[ port.to_i, proto ]] ||= { name: container["name"], address: address.to_s.delete("[]").presence || "0.0.0.0" }
        end
      end
      docker_published.each { |key, container| result[key] ||= container }
      result
    end
  end

  # [{ "address", "port", "target" => "80/tcp", "exposure" }] of the running
  # containers of the docker inventory; a port on the loopback is not published.
  def docker_published
    docker = server.inventory("docker")
    containers = docker&.collected? ? Array(docker.data["containers"]) : []
    containers.select { |container| container["state"] == "running" && container["ports"].is_a?(Array) }.each_with_object({}) do |container, result|
      container["ports"].each do |port|
        next unless port.is_a?(Hash) && port["port"].to_i.positive? && port["exposure"] != "loopback"

        proto = port["target"].to_s[%r{/(tcp|udp)\z}, 1] || "tcp"
        result[[ port["port"].to_i, proto ]] ||= { name: container["name"], address: port["address"].presence || "0.0.0.0" }
      end
    end
  end

  def build(port, proto, group, container)
    addresses = group.map { |entry| entry["address"] }.uniq
    scopes = group.map { |entry| entry["scope"] || Inventory::Collectors::Ports.scope(entry["address"].to_s) }
    scope = %w[public private local].find { |candidate| scopes.include?(candidate) }
    main = group.find { |entry| entry["process"] } || group.first
    container_name = container&.fetch(:name)
    unexpected = scope == "public" && expected_ports.any? && expected_ports.none? { |list| list.include?(port, proto) }

    Port.new(port: port, proto: proto, addresses: addresses, scope: scope, process: main["process"], unit: main["unit"], container: container_name,
             firewall: (scope == "public" ? firewall_state(port, proto, container_name) : nil), unexpected: unexpected)
  end

  def firewall_state(port, proto, container)
    return "unknown" if firewall["active"].nil?
    return "open" unless firewall_active? && firewall["default_incoming"] == "deny"
    return docker_user_rules.present? ? "docker_user" : "docker" if container

    rule_allows?(port, proto) ? "allowed" : "blocked"
  end

  def rule_allows?(port, proto)
    Array(firewall["allowed"]).any? do |rule|
      match = rule["rule"].to_s.match(RULE)
      next false unless match && (match[2].nil? || match[2] == proto)

      match[1].split(",").any? do |part|
        from, to = part.split(":").map(&:to_i)
        port.between?(from, to || from)
      end
    end
  end

  # SSH first: open to everyone, or only from the SSH sources of the server
  # (Elio's own address is added when they leave it out, or a reminder when
  # it is not known).
  def ssh_rules(ssh_port)
    sources = server.ssh_sources
    return [ allow_rule(ssh_port, "tcp", "ssh (Elio)") ] if sources.empty?

    [ I18n.t("inventory.port_analysis.ssh_sources", names: sources.map(&:name).join(", ")),
      *elio_rule(ssh_port),
      *sources.map { |source| "sudo ufw allow from #{source.cidr} to any port #{ssh_port} proto tcp comment 'ssh (#{source.comment_name})'" } ]
  end

  def elio_rule(ssh_port)
    return I18n.t("inventory.port_analysis.ssh_sources_elio") if elio_address.nil?
    return unless elio_locked_out?

    [ I18n.t("inventory.port_analysis.elio_added", address: elio_address), "sudo ufw allow from #{elio_address} to any port #{ssh_port} proto tcp comment 'ssh (Elio)'" ]
  end

  # One rule for the ports (several of one service: "80,443/tcp").
  def allow_rule(ports, proto, comment)
    ports = Array(ports)
    list = ports.join(",")
    return "sudo ufw allow #{list}/#{proto} comment '#{comment}'" unless ipv4_only?(ports.first, proto)

    "sudo ufw allow from 0.0.0.0/0 to any port #{list} proto #{proto} comment '#{comment}'"
  end

  def ipv4_only?(port, proto) = @ipv6.blocked && @ipv6.ports.none? { |list| list.include?(port, proto) }

  # Process or unit name, limited to safe characters for a ufw comment.
  # "Coolify billing-db" for a container of a Coolify resource (its own name
  # is the resource's uuid), else the container's name.
  def container_label(container)
    resource = CoolifyResource.for_container(coolify_resources, "name" => container)
    resource ? "Coolify #{resource.name}" : container
  end

  def coolify_resources = @coolify_resources ||= (Integration.enabled?(:coolify) ? server.coolify_resources.to_a : [])

  def comment_for(entry)
    ((entry.container && container_label(entry.container)) || entry.unit&.delete_suffix(".service") || entry.process || I18n.t("inventory.port_analysis.port", port: entry.port)).gsub(/[^\w .@-]/, "").first(40)
  end
end
