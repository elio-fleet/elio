# Texts to paste into an AI assistant, generated from what Elio knows about a
# server (its last inventory): which Uptime Kuma monitors to create, which
# firewall rules to set (the server's own firewall, and the OVHcloud network
# firewall when the extension is on), how to install its updates, how to
# harden its SSH access. In the reader's language. Never
# anything secret: no key, token, password or API credential, only names,
# addresses, ports and versions. The instructions of the administrator
# (AppSetting#prompt_instructions) come last, then those of the server's groups.
#
#   ServerPrompt.new(server).monitors
#   ServerPrompt.new(server).firewall
#   ServerPrompt.new(server).updates
#   ServerPrompt.new(server).ssh
class ServerPrompt
  KINDS = %i[monitors firewall updates ssh].freeze

  # Lists longer than this end with the number of the others.
  MAX_PACKAGES = 80

  def initialize(server)
    @server = server
  end

  def monitors
    document(:monitors, [
      server_section, addresses_section, dns_names_section, services_section, containers_section, ports_section, coolify_monitors_section,
      section(:existing_monitors, @server.uptime_kuma_monitors.order(:name).map { |monitor| monitor_line(monitor) })
    ])
  end

  def firewall
    overview = FirewallOverview.new(@server)
    ovh = overview.ovh_blocks.any?
    document(:firewall, [
      server_section, addresses_section, dns_names_section, ports_section(public_only: true), local_firewall_section,
      (ovh_firewall_section(overview) if ovh), ssh_sources_section
    ], variant: (ovh ? "ovh" : "local"))
  end

  def updates = document(:updates, [ server_section, state_section, fix_steps_section, pending_updates_section, services_section, containers_section ].compact)

  # Elio does not read sshd_config: the task starts by asking for it.
  def ssh = document(:ssh, [ server_section, addresses_section, ssh_access_section, ssh_sources_section, local_firewall_section ])

  private

  # Who logs in: Elio's own account, which must keep its access, and the
  # accounts with keys (how many of each type, never the keys).
  def ssh_access_section
    accounts = @server.account_snapshots.sort_by(&:unix_user).map do |account|
      types = account.keys.map(&:type).tally.map { |type, count| "#{count} #{type}" }
      t("ssh.account", user: account.unix_user, keys: types.join(", ").presence || t("none"))
    end
    section(:ssh_access, [ t("ssh.elio", user: @server.username), *accounts ])
  end

  # What an update must take care of: a reboot already waiting, units already failed.
  def state_section
    health = @server.inventory("health")&.data || {}
    failed = Array(health["failed_units"])
    section(:state, [ (t("updates.reboot_waiting") if health["reboot_required"]), (t("updates.failed_units", units: failed.join(", ")) if failed.any?) ].compact)
  end

  # The fix plan of the server (Vulnerabilities::FixCommands#steps), most serious first.
  def fix_steps_section
    rows = @server.server_vulnerabilities.fixable
    exploited = CveRating.where(exploited: true, cve: rows.select(:cve)).pluck(:cve).to_set
    section(:fix_steps, Vulnerabilities::FixCommands.new(@server, rows).steps.map do |step|
      serious = step.cves.select { |cve| exploited.include?(cve) }
      [ "[#{I18n.t("vulnerability.severities.#{step.severity}", default: step.severity)}] #{step_label(step)}", t("updates.cves", count: step.cves.size),
        (t("updates.exploited", cves: serious.join(", ")) if serious.any?), (t("updates.needs_reboot") if step.reboot),
        (t("updates.containers", names: step.containers.join(", ")) if step.containers.any?),
        (t("updates.commands", commands: step.commands.join(" ; ")) if step.commands.any?) ].compact.join(" — ")
    end)
  end

  def step_label(step)
    case step.kind
    when :packages then t("updates.packages", names: limited(step.packages))
    when :reboot then t("updates.reboot_step", kernel: step.name)
    when :compose then t("updates.compose", name: step.name, images: step.images.join(", "))
    else t("updates.image", name: step.name)
    end
  end

  def pending_updates_section
    packages = @server.packages.upgradable.order(:name)
    lines = packages.limit(MAX_PACKAGES).map { |package| "#{package.name} #{package.version} → #{package.available_version}#{" (#{t("updates.security")})" if package.security}" }
    others = packages.count - lines.size
    lines << t("updates.others", count: others) if others.positive?
    section(:pending_updates, lines)
  end

  def limited(names) = names.first(MAX_PACKAGES).join(", ") + (names.size > MAX_PACKAGES ? " +#{names.size - MAX_PACKAGES}" : "")

  def t(key, **options) = I18n.t("server_prompt.#{key}", **options)

  def document(kind, sections, variant: nil)
    key = [ kind, variant ].compact.join(".")
    instructions = [ AppSetting.current.prompt_instruction(kind), *group_instructions ].compact.join("\n\n").presence
    [ t("#{key}.intro"), *sections.compact, "## #{t("task")}\n#{t("data_only")}\n\n#{t("#{key}.task", ssh_port: @server.port)}",
      ("## #{t("instructions")}\n#{instructions}" if instructions) ].compact.join("\n\n")
  end

  # A server in several groups gets the instructions of each, under its name.
  def group_instructions
    @server.server_groups.select { |group| group.prompt_instructions.present? }.sort_by(&:name).map { |group| t("group_instructions", name: group.name, text: group.prompt_instructions) }
  end

  # "## Title\n- line\n- line", or "(none)" under the title when empty.
  def section(key, lines)
    "## #{t("sections.#{key}")}\n" + (lines.any? ? lines.map { |line| "- #{line}" }.join("\n") : t("none"))
  end

  def os = @server.inventory("os")&.data || {}

  def server_section
    groups = @server.server_groups.map { |group| [ group.name, (t("expected_ports", ports: group.expected_port_list.to_s) if group.expected_ports.present?) ].compact.join(" ") }
    section(:server, [
      t("fields.name", value: @server.name),
      (t("fields.hostname", value: os["hostname"]) if os["hostname"].present?),
      (t("fields.system", value: [ os["name"], os["kernel"] ].compact.join(", ")) if os["name"]),
      (t("fields.virtualization", value: os["virtualization"]) if os["virtualization"].present?),
      t("fields.ssh", value: "#{@server.host}:#{@server.port}"),
      (t("fields.groups", value: groups.join(" ; ")) if groups.any?),
      (t("fields.expected_ports", value: @server.expected_ports) if @server.expected_ports.present?)
    ].compact)
  end

  def addresses_section
    collected = Array(@server.inventory("network")&.data&.dig("addresses")).reject { |address| address["temporary"] }
    lines = collected.map do |address|
      details = [ address["family"], t("scopes.#{address["scope"]}", default: address["scope"].to_s), address["interface"], (address["kind"] unless address["kind"].in?([ nil, "ethernet" ])) ]
      "#{address["address"]}#{"/#{address["prefix"]}" if address["prefix"]} (#{details.compact.join(", ")})"
    end
    lines += Array(@server.extra_addresses).map { |address| "#{address} (#{t("manual_address")})" }
    section(:addresses, lines)
  end

  # The DNS names that point to the server (OVHcloud, Technitium…), with their source.
  def dns_names_section
    records = @server.dns_records.order(:name, :record_type, :source).to_a
    return if records.empty? && !DnsRecord.exists?

    section(:dns_names, records.map { |record| "#{record.name} (#{record.record_type} #{record.value}, #{record.source_label})" })
  end

  def services = @server.inventory("services")&.data || {}

  def services_section
    units = Array(services["units"]).select { |unit| unit["active"] == "active" }.sort_by { |unit| unit["name"] }
    section(:services, units.map { |unit| [ unit["name"], unit["description"] ].compact.join(" — ") })
  end

  def containers_section
    containers = Array(services["containers"])
    return if containers.empty? && services["docker"].nil?

    section(:containers, containers.sort_by { |container| container["name"].to_s }.map do |container|
      [ container["name"], t("container", image: container["image"], state: container["state"]),
        (t("published", ports: container["ports"]) if container["ports"]), (t("compose", project: container["project"]) if container["project"]),
        (CoolifyResource.for_container(coolify_resources, container)&.then { |coolify| t("coolify.port", name: coolify.name, kind: coolify.kind_label.downcase) }) ].compact.join(", ")
    end)
  end

  def ports_section(public_only: false)
    analysis = Inventory::PortAnalysis.new(@server)
    return section(:ports, []).sub(t("none"), t("no_ports_inventory")) unless analysis.collected?

    ports = public_only ? analysis.public_ports : analysis.ports
    section(public_only ? :public_ports : :ports, ports.map do |port|
      coolify = port.container && CoolifyResource.for_container(coolify_resources, "name" => port.container)
      what = [ port.process, (port.unit if port.unit && port.unit != port.process), (t("in_container", container: port.container) if port.container),
               (t("coolify.port", name: coolify.name, kind: coolify.kind_label.downcase) if coolify) ].compact.uniq.join(", ")
      [ "#{port.key} #{t("on", addresses: port.addresses.join(", "))} (#{t("scopes.#{port.scope}", default: port.scope)})",
        (what.presence && "— #{what}"), ("[#{t("unexpected")}]" if port.unexpected), ("[#{t("local_firewall.#{port.firewall}", default: port.firewall.to_s)}]" if public_only && port.firewall) ].compact.join(" ")
    end)
  end

  def local_firewall_section
    analysis = Inventory::PortAnalysis.new(@server)
    firewall = analysis.firewall
    lines = [ analysis.firewall_label ]
    lines += Array(firewall["allowed"]).map do |rule|
      from = rule["from"] || t("anywhere")
      family = { "ipv4" => "IPv4", "ipv6" => "IPv6" }[rule["family"]]
      family ? t("allowed_rule_family", rule: rule["rule"], from: from, family: family) : t("allowed_rule", rule: rule["rule"], from: from)
    end
    lines << t("ipv6_open") if analysis.ipv6_open?
    unless (docker_rules = analysis.docker_user_rules).nil?
      lines += docker_rules.any? ? docker_rules.map { |rule| t("docker_user_rule", rule: rule) } : [ t("docker_user_empty") ]
    end
    section(:local_firewall, lines)
  end

  # Where SSH must be reachable from (SshSource), when the list is not empty.
  def ssh_sources_section
    sources = @server.ssh_sources
    return if sources.empty?

    section(:ssh_sources, [ t("ssh_sources_rule", port: @server.port), *sources.map(&:label) ])
  end

  def ovh_firewall_section(overview)
    blocks = overview.ovh_blocks
    lines = blocks.flat_map do |block|
      firewalls = block.data["firewall"]
      next [ t("ovh.not_read", block: block.name) ] if firewalls.nil?
      next [ t("ovh.none", block: block.name) ] if firewalls.empty?

      firewalls.flat_map do |ip, firewall|
        rules = Array(firewall["rules"]).sort_by { |rule| rule["sequence"].to_i }
        [ t(firewall["enabled"] ? "ovh.enabled" : "ovh.disabled", ip: ip, count: rules.size),
          *rules.map { |rule| "  #{t("ovh.rule", sequence: rule["sequence"], action: rule["action"], protocol: rule["protocol"] || "any", port: rule["destinationPort"] || "*", source: rule["source"] || "any", option: [ rule["tcpOption"], rule["fragments"] && "fragments", rule["sourcePort"].presence && "source port #{rule["sourcePort"]}" ].compact.join(" "))}".rstrip } ]
      end
    end
    ipv6 = overview.ipv6_bypassing_ovh
    lines << t("ovh.ipv6_not_covered", addresses: overview.public_ipv6.join(", "), ports: ipv6.map(&:key).join(", ")) if ipv6.any?
    section(:ovh_firewall, lines)
  end

  # The domains of the applications and services Coolify runs here, with the
  # health check set in Coolify and the probe that already watches each (by
  # the host of its URL or its host name, attached to any server).
  def coolify_monitors_section
    resources = @server.coolify_resources.select { |resource| CoolifyResource::RESOURCE_KINDS.include?(resource.kind) && resource.domains.any? }.sort_by(&:name)
    return if resources.empty?

    monitors = UptimeKumaMonitor.all.to_a
    lines = resources.flat_map do |resource|
      urls = Array(resource.data["urls"])
      resource.domains.map do |domain|
        host = Integrations::Coolify::DomainCheck.host(domain)
        url = urls.find { |candidate| candidate.sub(%r{\Ahttps?://}i, "").casecmp?(domain) } || "https://#{domain}"
        monitor = UptimeKumaMonitor.for_host(monitors, host)
        health = if resource.kind == "application"
          resource.data["health_check"] ? t("coolify.health_check_on", path: resource.data["health_check_path"] || "/") : t("coolify.health_check_off")
        end
        [ "#{url} (#{[ resource.name, resource.kind_label.downcase, resource.state ].compact.join(", ")})", health,
          (monitor ? t("coolify.monitored", name: monitor.name) : t("coolify.not_monitored")) ].compact.join(" — ")
      end
    end
    section(:coolify, lines)
  end

  def coolify_resources = @coolify_resources ||= (Integration.enabled?(:coolify) ? @server.coolify_resources.to_a : [])

  def monitor_line(monitor)
    [ monitor.name, "(#{[ monitor.monitor_type, monitor.target ].compact.join(", ")})", "— #{monitor.state}" ].join(" ")
  end
end
