require "json"

# Network of a server: every interface with its addresses (IPv4 / IPv6,
# prefix, public / private / local), its kind (ethernet, WireGuard, bridge,
# VLAN, tunnel…), MAC address and state, from `ip -j` (iproute2); its routes
# (the default ones give the gateways) and the DNS servers it asks
# (resolv.conf), read-only, without root. Also the address Elio (or its jump
# host) connects from, as the server sees it: the one its firewall must let in.
# Loopback and link-local addresses, and the interfaces of containers
# (Docker bridges, the host side of veth pairs) are left out: they say
# nothing about how to reach the server; so are the tunnels that are off
# without an address (tunl0, sit0, gre0… created by their kernel module). Inside a container (an LXC on
# Proxmox), eth0 is itself a veth: it is the server's network card, kept as
# ethernet. The addresses feed the matching of external resources
# (Uptime Kuma probes, OVH IPs) with the servers.
class Inventory::Collectors::Network < Inventory::Collector
  KINDS = %w[wireguard ethernet wifi bridge vlan bond tun tap tunnel vxlan other].freeze # labels: inventory.network_kinds.*
  VPN_KINDS = %w[wireguard tun tap tunnel].freeze
  CONTAINER_INTERFACE = /\A(docker\d*|br-[0-9a-f]{12}|veth|cni|flannel|cali|vethwe|lxcbr|virbr)/

  def collect
    result = run("inventory.network")
    raise Error, I18n.t("inventory.collectors.network.failed", exit_status: (result.stderr.strip.presence || "code #{result.exit_status}")) if result.stdout.blank?

    sections = self.class.sections(result.stdout)
    return unsupported(I18n.t("inventory.collectors.network.no_ip")) if sections["addr"].to_s.strip == "unsupported"

    ok(self.class.parse(sections))
  rescue JSON::ParserError
    raise Error, I18n.t("inventory.collectors.network.unreadable")
  end

  def self.parse(sections)
    kinds = parse_links(sections["link"].to_s)
    interfaces = JSON.parse(sections["addr"].to_s.presence || "[]").filter_map do |entry|
      name = entry["ifname"].to_s
      kind = kinds[name] || kind_from_link_type(entry["link_type"])
      next if entry["link_type"] == "loopback" || name.match?(CONTAINER_INTERFACE)

      kind = "ethernet" if kind == "veth"

      addresses = Array(entry["addr_info"]).filter_map do |info|
        next unless %w[inet inet6].include?(info["family"]) && info["local"]
        next if info["scope"] == "link" || info["scope"] == "host"

        { "address" => info["local"], "family" => info["family"] == "inet" ? "ipv4" : "ipv6", "prefix" => info["prefixlen"],
          "scope" => Inventory::IpScope.of(info["local"]), "temporary" => (true if info["temporary"]) }.compact
      end
      up = Array(entry["flags"]).include?("UP")
      next if kind == "tunnel" && !up && addresses.empty?

      { "name" => name, "kind" => kind, "state" => entry["operstate"], "mac" => mac(entry["address"]),
        "up" => up, "addresses" => addresses }.compact
    end
    { "interfaces" => interfaces, "addresses" => interfaces.flat_map { |interface| interface["addresses"].map { |address| address.merge("interface" => interface["name"], "kind" => interface["kind"]) } },
      "routes" => parse_routes(sections["route"], "ipv4") + parse_routes(sections["route6"], "ipv6"), "dns" => parse_dns(sections["dns"]), "elio_address" => parse_client(sections["client"]) }.compact
  end

  # Routes of the main table, from `ip -j route`: destination ("default" for
  # the gateways), gateway, interface, metric. Link-local IPv6 routes, the
  # routes of container interfaces and the special ones (unreachable,
  # blackhole…) are left out. A multipath route keeps its first hop.
  def self.parse_routes(text, family)
    JSON.parse(text.to_s.presence || "[]").filter_map do |entry|
      hop = Array(entry["nexthops"]).first || entry
      interface = hop["dev"].to_s
      next if entry["type"].present? || entry["dst"].to_s.start_with?("fe80:") || interface.match?(CONTAINER_INTERFACE)

      { "destination" => entry["dst"], "gateway" => hop["gateway"], "interface" => interface.presence, "family" => family, "metric" => entry["metric"] }.compact
    end
  rescue JSON::ParserError
    []
  end

  # DNS servers: the `nameserver` lines of resolv.conf (the one systemd-resolved
  # writes when it runs, which names the real servers rather than its stub).
  def self.parse_dns(text)
    text.to_s.lines.filter_map { |line| line[/\Anameserver\s+(\S+)/, 1] }.uniq
  end

  def self.parse_client(text)
    address = text.to_s.strip.split("%").first
    address if address.present? && Inventory::IpScope.ip?(address)
  end

  # nil for a tunnel, whose link-layer address is an IP or zeros.
  def self.mac(address) = (address if address.to_s.match?(/\A\h{2}(:\h{2}){5}\z/) && address != "00:00:00:00:00:00")

  # ifname => kind, from `ip -d -j link` (linkinfo.info_kind).
  def self.parse_links(text)
    JSON.parse(text.presence || "[]").to_h do |entry|
      info_kind = entry.dig("linkinfo", "info_kind")
      kind = case info_kind
      when nil then kind_from_link_type(entry["link_type"], wireless: entry["ifname"].to_s.start_with?("wl"))
      when "wireguard", "bridge", "vlan", "bond", "veth", "vxlan" then info_kind
      when "tun" then entry.dig("linkinfo", "info_data", "type") == "tap" ? "tap" : "tun"
      when "ipip", "gre", "sit", "ip6tnl", "gretap" then "tunnel"
      else "other"
      end
      [ entry["ifname"].to_s, kind ]
    end
  rescue JSON::ParserError
    {}
  end

  def self.kind_from_link_type(link_type, wireless: false)
    case link_type
    when "ether" then wireless ? "wifi" : "ethernet"
    when "none" then "tunnel"
    else "other"
    end
  end

  # Summary kept on the server for matching: every address, public ones first.
  def self.server_attributes(data)
    addresses = Array(data["addresses"]).sort_by { |address| [ address["scope"] == "public" ? 0 : 1, address["family"] == "ipv4" ? 0 : 1 ] }
    { ip_addresses: addresses.map { |address| address["address"] }.uniq }
  end

  # Addresses that appeared or disappeared, public and private (temporary
  # IPv6 privacy addresses aside), with their scope for the summary.
  def self.changes(previous, data)
    stable = ->(entries) { Array(entries).reject { |address| address["temporary"] }.to_h { |address| [ address["address"], address["scope"] ] } }
    before = stable.(previous["addresses"])
    after = stable.(data["addresses"])

    (after.keys - before.keys).sort.map { |address| { kind: :ip_address_added, data: { address: address, scope: after[address] } } } +
      (before.keys - after.keys).sort.map { |address| { kind: :ip_address_removed, data: { address: address, scope: before[address] } } }
  end
end
