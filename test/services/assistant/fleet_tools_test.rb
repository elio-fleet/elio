require "test_helper"

class Assistant::FleetToolsTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup do
    @web = servers(:web)
    inventory!(@web, "os", { "hostname" => "web.internal.example", "kernel" => "6.1.0-25-amd64", "cpus" => 4 })
    inventory!(@web, "health", { "load_percent" => 12, "memory" => { "used_percent" => 40 }, "disk_max_percent" => 91, "reboot_required" => true, "failed_units" => [ "nginx.service" ],
                                 "disks" => [ { "mount" => "/", "used_percent" => 91 } ], "updates" => { "total" => 5, "security" => 2 } })
    inventory!(@web, "network", { "interfaces" => [ { "name" => "eth0" } ] })
    @web.update_columns(os_name: "Debian GNU/Linux 12 (bookworm)", os_id: "debian", os_version: "12", health_status: "crit", docker_status: "warn", ip_addresses: [ "203.0.113.7" ], inventoried_at: 10.minutes.ago,
                        health_reasons: [ reason("health.disk", tone: "crit", mount: "/", percent: 91), reason("health.port_unexpected", port: "8080/tcp"), reason("health.service_failed", name: "nginx.service"),
                                          reason("integrations.ovh.health.firewall_disabled", ip: "203.0.113.7") ],
                        docker_reasons: [ reason("health.container_unhealthy", name: "shop") ])
    @web.server_groups = [ ServerGroup.create!(name: "Shop floor", color: "red") ]
  end

  test "the overview gives the figures and the problems, the most serious server first, in English" do
    overview = I18n.with_locale(:fr) { ask("fleet_overview") }

    assert_equal [ Server.count, { "Production" => 1, "Shop floor" => 1 } ], overview.values_at("servers", "groups")
    assert_equal({ "pending" => 2, "servers" => 1 }, overview["security_updates"])
    assert_equal %w[Database Web], overview.dig("servers_with_problems", "servers").map { |server| server["name"] }
    web = overview.dig("servers_with_problems", "servers").last
    assert_includes web["problems"], { "severity" => "critical", "text" => "Disk / at 91%" }
    assert_equal 5, web["problems"].size
    assert_not web.key?("problems_not_shared")
    assert_equal "https://elio.example/", overview["url"]
  end

  test "a closed category leaves no trace, except how many problems are left out" do
    closed = ask("fleet_overview", categories: [])
    web = closed.dig("servers_with_problems", "servers").find { |server| server["name"] == "Web" }
    assert_equal [ "Disk / at 91%" ], web["problems"].map { |problem| problem["text"] }
    assert_equal 4, web["problems_not_shared"]
    assert_empty %w[security_updates serious_fixable_vulnerabilities unknown_ssh_keys] & closed.keys

    texts = [ closed, ask("list_servers", categories: []), ask("get_server", categories: [], server: "Web") ].map(&:to_json).join
    [ "203.0.113.7", @web.host, "web.internal", "nginx", "8080", "shop", "eth0", "security" ].each { |secret| assert_not_includes texts, secret }
  end

  test "a reason that names an address needs the addresses too" do
    assert_equal %w[extensions addresses], Assistant::Reasons.categories(reason("integrations.ovh.health.firewall_disabled", ip: "203.0.113.7"))
    assert_equal %w[extensions addresses], Assistant::Reasons.categories(reason("integrations.coolify.health.dns_elsewhere", targets: [ "2001:db8::1" ]))
    assert_equal %w[extensions], Assistant::Reasons.categories(reason("integrations.coolify.health.stopped", name: "shop"))
  end

  test "every health reason of Elio is classified; an unknown one asks for everything" do
    keys = I18n.t("health", locale: :en).keys.map(&:to_s) - %w[cve image]
    keys.each { |key| assert_not_equal Assistant::CATEGORIES, Assistant::Reasons.categories(reason("health.#{key}")), "health.#{key} is not classified in Assistant::Reasons" }
    assert_equal Assistant::CATEGORIES, Assistant::Reasons.categories(reason("health.something_new"))
    assert_equal Assistant::CATEGORIES, Assistant::Reasons.categories({ "text" => "old" })
  end

  test "servers are listed with filters that add up, and the total" do
    assert_equal Server.count, ask("list_servers")["total"]
    assert_equal [ "Web" ], ask("list_servers", group: "shop floor", state: "crit", system: "debian 12", search: "203.0.113.7")["servers"].map { |server| server["name"] }
    assert_equal 0, ask("list_servers", state: "ok", group: "Shop floor")["total"]
    assert_match(/The groups are: .*Shop floor/, ask("list_servers", group: "nope"))
  end

  test "without the addresses, a search does not confirm one" do
    assert_equal 0, ask("list_servers", categories: [], search: "203.0.113.7")["total"]
    assert_equal 1, ask("list_servers", categories: [], search: "web")["total"]
  end

  test "one server: system, support, health, and when it was read" do
    server = ask("get_server", server: "web")

    assert_equal [ "Web", "crit", [ "Shop floor" ] ], server.values_at("name", "state", "groups")
    assert_equal({ "state" => "supported", "until" => "2028-06-30" }, server.dig("system", "support")) if Date.current < Date.new(2027, 12, 30)
    assert_equal [ 91, true ], [ server.dig("health", "disks", 0, "used_percent"), server.dig("health", "reboot_required") ]
    assert_equal [ "203.0.113.7" ], server.dig("network", "addresses") & [ "203.0.113.7" ]
    assert_equal "never_collected", server.dig("inventory", "packages", "status")
    assert_equal @web.inventory("health").collected_at.utc.iso8601, server.dig("inventory", "health", "read_at")
    assert_equal "https://elio.example/servers/#{@web.id}", server["url"]
  end

  test "an unknown server: the model is told the close names" do
    assert_match(/Close names: Web/, ask("get_server", server: "we"))
    assert_match(/list_servers/, ask("get_server", server: "%"))
  end

  test "the history: figures and a bounded number of points" do
    freeze_time
    100.times { |index| @web.health_samples.create!(collected_at: (index * 10).minutes.ago, load_percent: index % 50, memory_percent: 40, disk_percent: 90) }
    history = ask("health_history", server: "Web")

    assert_equal [ 0.0, 49.0, 0.0 ], history.dig("summary", "load").values_at("lowest", "highest", "latest")
    assert_operator history["points"].size, :<=, Assistant::Tools::HealthHistory::POINTS
    assert_equal %w[at load_percent memory_percent disk_percent], history["columns"]
    assert_match(/Possible periods: 24h, 7d, 30d/, ask("health_history", server: "Web", period: "1y"))
    assert_equal({}, ask("health_history", server: "Backup")["summary"])
  end

  test "a reading that failed says why, without the addresses not shared" do
    servers(:web).inventory_snapshots.find_or_initialize_by(category: "health").update!(status: "error", message: "203.0.113.7: connection timed out", checked_at: Time.current)
    assert_match(/203\.0\.113\.7: connection timed out/, ask("get_server", server: "Web").to_json)
    closed = ask("get_server", server: "Web", categories: []).to_json
    assert_match(/connection timed out/, closed)
    assert_not_includes closed, "203.0.113.7"
  end
end
