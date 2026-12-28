# "Who serves shop.example.com?", "what is 203.0.113.7?", "who listens on
# 5432?": one text looked for in everything Elio knows, a few results of each
# kind, with the tool that tells more.
class Assistant::Tools::Find < Assistant::Tool
  PER_KIND = 10
  PORT = %r{\A(\d{1,5})(?:/(tcp|udp))?\z}i
  URL_PARTS = %r{\A[a-z][a-z0-9+.-]*://|[/?#].*\z}i

  describe "find", "Where something is in the fleet, when you do not know which tool to ask: a domain or URL, an IP address, a port (5432 or 53/udp), or part of the name of a container, image, " \
                   "Coolify application, commit, package, systemd unit or server. A few results of each kind; `more_with` names the tool that lists them all. " \
                   "A domain leads to a server by its DNS; the application or container that answers is under applications and containers. For a CVE, use get_vulnerability.",
           properties: { text: SEARCH.merge(description: "What to look for.", minLength: 2) }, required: [ :text ]

  def answer(text:)
    @text = text.strip
    # A path is part of the name of an image: only a URL is reduced to its host.
    @text = @text.gsub(URL_PARTS, "").sub(/:\d+\z/, "") if @text.include?("://")
    raise Refused, "Give at least two characters to look for." if @text.length < 2

    @servers = servers_in
    found = (port = @text.match(PORT)) ? { ports: ports(port[1].to_i, port[2]&.downcase) } : by_text
    looked_in = found.compact.keys
    { searched: (@text if @text != text.strip), looked_in: looked_in, not_looked_in: not_looked_in(found), **found.compact.reject { |_, group| group[:total].zero? },
      **(looked_in.include?(:containers) ? { containers_reading: coverage(@servers, "docker") } : {}), **(looked_in.include?(:ports) ? { ports_reading: coverage(@servers, "ports") } : {}) }
  end

  private

  # nil: a kind the settings close, or whose extension is off.
  def by_text
    { servers: servers, dns_records: dns_records, applications: applications, monitors: monitors, hosting: hosting,
      containers: containers, packages: packages, units: units }
  end

  def not_looked_in(found)
    closed = found.select { |_, group| group.nil? }.keys
    { kinds: closed, because: "not shared with assistants, or extension off" } if closed.any?
  end

  def group(rows, more_with)
    { total: rows.size, results: rows.first(PER_KIND).map { |row| shareable(yield(row).compact) }, more_with: (more_with if rows.size > PER_KIND) }.compact
  end

  def servers
    found = @servers.select { |server| text_found?(@text, server.name, *(reads?(:addresses) ? [ server.host, server.hostname, *server.addresses ] : [])) }
    group(found, "list_servers") { |server| { name: server.name, state: server.health_status, url: link(routes.server_path(server)) } }
  end

  # An address gives the names that lead to it; a name without a record of its own, the wildcard that answers for it.
  def dns_records
    return unless Assistant::Tools::ListDnsRecords.available?(@categories)

    names = DnsRecord.names_pointing_to(@text)
    records = DnsRecord.preload(:server).order(:name, :record_type, :source, :value)
    found = names ? records.where(name: names) : records.where("dns_records.name ILIKE :q OR dns_records.value ILIKE :q", q: JournalSearch.like(@text))
    found = records.where(name: wildcards) if names.nil? && found.none?
    group(found.to_a, "list_dns_records") { |record| { name: record.name, type: record.record_type, value: record.value, source: record.source_label, disabled: (true if record.disabled), server: record.server&.name } }
  end

  # "*.example.com" for shop.example.com: the closest one that exists.
  def wildcards
    labels = @text.downcase.split(".")
    candidates = (1..labels.size - 2).map { |index| "*.#{labels.drop(index).join(".")}" }
    known = DnsRecord.where(name: candidates).distinct.pluck(:name)
    candidates.find { |name| known.include?(name) }
  end

  def applications
    return unless Assistant::Tools::ListApplications.available?(@categories)

    found = CoolifyResource.resources.includes(:server).ordered.select { |resource| text_found?(@text, resource.name, *(resource.domains if reads?(:addresses))) || resource.runs_commit?(@text) }
    group(found, "list_applications") do |resource|
      { name: resource.name, kind: resource.kind, state: resource.state, server: resource.server&.name, domains: (resource.domains.presence if reads?(:addresses)), commit: resource.current_commit }
    end
  end

  def monitors
    return unless Assistant::Tools::ListMonitors.available?(@categories)

    found = UptimeKumaMonitor.includes(:server).by_name.select { |monitor| text_found?(@text, monitor.name, (monitor.target if reads?(:addresses))) }
    group(found, "list_monitors") { |monitor| { name: monitor.name, state: monitor.state, target: (monitor.target if reads?(:addresses)), server: monitor.server&.name } }
  end

  def hosting
    return unless reads?(:extensions) && Integration.enabled?(:ovh)

    found = OvhResource.where(kind: [ *OvhResource::SERVICE_KINDS, "ip" ]).includes(:server).order(:kind, :name).select { |resource| text_found?(@text, resource.name, *(resource.addresses if reads?(:addresses))) }
    group(found, "list_hosting") { |resource| { name: resource.name, kind: resource.kind_label, server: resource.server&.name } }
  end

  def containers
    return unless reads?(:docker)

    all = @servers.flat_map { |server| Array(server.inventory("docker")&.data&.dig("containers")).map { |container| [ server, container ] } }
    found = all.select { |_, container| text_found?(@text, container.values_at("name", "image", "project", "service")) }
    group(found, "list_containers") { |server, container| { server: server.name, **container.slice("name", "image", "state", "project").symbolize_keys } }
  end

  def packages
    return unless reads?(:packages)

    counts = Inventory::Package.search(@text).where.not(manager: "docker").group(:name).distinct.count(:server_id)
    group(counts.sort_by { |name, _| [ name.casecmp?(@text) ? 0 : 1, name ] }, "search_packages") { |name, servers| { name: name, server_count: servers } }
  end

  def units
    return unless reads?(:services)

    all = @servers.flat_map { |server| Array(server.inventory("services")&.data&.dig("units")).map { |unit| [ server, unit ] } }
    group(all.select { |_, unit| text_found?(@text, unit["name"]) }, "list_services") { |server, unit| { server: server.name, name: unit["name"], state: unit["active"] } }
  end

  def ports(number, proto)
    return unless reads?(:firewall)

    found = @servers.flat_map { |server| Inventory::PortAnalysis.new(server).ports.select { |port| port.port == number && (proto.nil? || port.proto == proto) }.map { |port| [ server, port ] } }
    group(found.sort_by { |_, port| port.public? ? 0 : 1 }, "server_firewall") do |server, port|
      { server: server.name, port: port.key, scope: port.scope, process: port.process, container: (port.container if reads?(:docker)), firewall: port.firewall }
    end
  end
end
