# Everything about the machine itself; the packages, services, containers…
# have their own tools.
class Assistant::Tools::GetServer < Assistant::Tool
  SYSTEM = %w[kernel kernel_latest arch virtualization hardware hypervisor hypervisor_version cpus cpu_model cpu_cores memory_bytes timezone booted_at].freeze
  # The categories of the inventory (Inventory::Collector), and what they need here.
  COLLECTED = { "os" => nil, "health" => nil, "network" => "addresses", "packages" => "packages", "services" => "services", "scheduled_tasks" => "services",
                "docker" => "docker", "ports" => "firewall" }.freeze

  describe "get_server", "One server: its problems, system, end of support, load, memory, disks, network, and when each part of its inventory was read.",
           properties: { server: SERVER }, required: [ :server ]

  def answer(server:)
    server = find_server(server)
    {
      name: server.name, state: server.health_state, **problems(server), groups: server.server_groups.map(&:name),
      connection: connection(server), system: system(server), health: health(server), network: (network(server) if reads?(:addresses)),
      inventory: COLLECTED.filter_map { |name, category| [ name, reading(server.inventory(name)) ] if category.nil? || reads?(category) }.to_h,
      url: link(routes.server_path(server))
    }
  end

  private

  def connection(server)
    { reachable: server.reachable, checked_at: time(server.last_checked_at), last_seen_at: time(server.last_reachable_at), elio_key_accepted: server.ssh_ok }.compact
  end

  def system(server)
    support = Inventory::EndOfLife.status(server.os_id, server.os_version)
    { name: server.os_name, support: ({ state: support.state, until: support.date.iso8601 } if support.known?),
      **(server.inventory(:os)&.data || {}).slice(*SYSTEM).symbolize_keys }.compact
  end

  def health(server)
    data = server.inventory(:health)&.data or return
    trend = Inventory::DiskTrend.new(server)
    {
      read_at: time(server.inventory(:health).collected_at), load_averages: data["load"], load_percent: data["load_percent"], memory: data["memory"], swap: data["swap"],
      disks: Array(data["disks"]).map { |disk| disk.slice("mount", "type", "size", "used", "available", "used_percent", "inodes_used_percent") },
      fullest_disk_full_on: trend.full_on&.iso8601, reboot_required: data["reboot_required"], clock_synchronized: data["ntp_synchronized"],
      out_of_memory_kills_24h: data["oom_kill_events"], updates: (data["updates"] if reads?(:packages)), failed_units: (data["failed_units"] if reads?(:services))
    }.compact
  end

  def network(server)
    data = server.inventory(:network)&.data || {}
    { ssh_address: server.host, ssh_port: server.port, ssh_user: server.username, hostname: server.hostname, addresses: server.addresses, dns_names: server.dns_names,
      interfaces: data["interfaces"], routes: data["routes"], dns_servers: data["dns"] }.compact_blank
  end
end
