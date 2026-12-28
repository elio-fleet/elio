require "test_helper"

class Assistant::FindToolsTest < ActiveSupport::TestCase
  include AssistantHelpers
  include UptimeKumaHelpers
  include OvhHelpers
  include CoolifyHelpers

  COMMIT = "889e2fc0d1b2a3948576aabbccddeeff00112233".freeze

  setup do
    @web, @db = servers(:web), servers(:db)
    enable_uptime_kuma
    enable_ovh
    @coolify = enable_coolify.connections.sole
    @web.update_columns(ip_addresses: [ "203.0.113.7" ])
    UptimeKumaMonitor.create!(monitor_id: "1", name: "Shop", url: "https://shop.example.com/", status: 1, server: @web)
    dns!("1", "shop.example.com", "203.0.113.7", @web)
    dns!("2", "*.apps.example.com", "203.0.113.7", @web)
    dns!("3", "old.example.com", "203.0.113.7", @web)
    CoolifyResource.create!(connection: @coolify, kind: "application", uuid: "a1", name: "front", status: "running", server: @web,
                            data: { "domains" => [ "shop.example.com", "wiki.apps.example.com/docs" ],
                                    "deployments" => [ { "status" => "failed", "commit" => "f" * 40, "at" => "2026-12-02T10:00:00Z" }, { "status" => "finished", "commit" => COMMIT, "at" => "2026-12-01T10:00:00Z" } ] })
    inventory!(@web, "docker", { "docker" => "ok", "images" => [], "containers" => [ { "name" => "shop-worker", "image" => "registry.example.com/shop:1", "state" => "running" } ] })
    inventory!(@web, "ports", { "listening" => [ port(443, "0.0.0.0", "public", "caddy"), port(5432, "127.0.0.1", "local", "postgres") ], "firewall" => { "tool" => "ufw", "active" => true, "default_incoming" => "deny", "allowed" => [ { "rule" => "443/tcp" } ] } })
    inventory!(@db, "ports", { "listening" => [ port(5432, "0.0.0.0", "public", "postgres") ], "firewall" => { "tool" => "none", "active" => false } })
  end

  def dns!(id, name, value, server) = DnsRecord.create!(source: "ovh", source_id: id, zone: "example.com", name: name, record_type: "A", value: value, server: server)

  def port(number, address, scope, process) = { "port" => number, "proto" => "tcp", "address" => address, "scope" => scope, "process" => process }

  test "a domain leads to its records, application, probe and containers, even given as a URL" do
    found = ask("find", text: "https://shop.example.com:443/cart?id=1")
    assert_equal "shop.example.com", found["searched"]
    assert_equal [ "Web" ], found.dig("dns_records", "results").map { |record| record["server"] }
    assert_equal [ "front" ], found.dig("applications", "results").map { |application| application["name"] }
    assert_equal [ "Shop" ], found.dig("monitors", "results").map { |monitor| monitor["name"] }
    assert_equal [ "shop-worker" ], ask("find", text: "shop-w").dig("containers", "results").map { |container| container["name"] }
  end

  test "a name without a record is answered by the closest wildcard" do
    found = ask("find", text: "wiki.apps.example.com")
    assert_equal [ "*.apps.example.com" ], found.dig("dns_records", "results").map { |record| record["name"] }
    assert_nil ask("find", text: "nothing.example.org")["dns_records"]
  end

  test "an address, a port and a commit" do
    found = ask("find", text: "203.0.113.7")
    assert_equal [ "Web" ], found.dig("servers", "results").map { |server| server["name"] }
    assert_equal 3, found.dig("dns_records", "total")
    assert_equal [ %w[Database public], %w[Web local] ], ask("find", text: "5432").dig("ports", "results").map { |entry| entry.values_at("server", "scope") }
    assert_nil ask("find", text: "5432/udp")["ports"]

    assert_equal [ "front" ], ask("find", text: "889e2fc").dig("applications", "results").map { |application| application["name"] }
    assert_equal COMMIT, ask("list_applications", search: "889e2fc")["applications"].sole["running_commit"]
    assert_equal 0, ask("list_applications", search: "fffffff")["total"], "a failed deployment does not run"
    assert_equal 1, ask("list_applications", search: "wiki.apps")["total"]
  end

  test "what is closed is neither found nor confirmed, and said" do
    closed = ask("find", text: "shop.example.com", categories: %w[extensions])
    assert_includes closed.dig("not_looked_in", "kinds"), "dns_records"
    assert_nil closed["applications"]
    assert_nil closed["monitors"]
    assert_nil ask("find", text: "203.0.113.7", categories: [])["servers"]
    assert_equal [ "ports" ], ask("find", text: "5432", categories: []).dig("not_looked_in", "kinds")
    assert_equal 0, ask("list_applications", search: "wiki.apps", categories: %w[extensions])["total"]
  end

  test "the exposed ports of the fleet, the unfiltered ones first, with the OVH firewall" do
    OvhResource.create!(kind: "ip", external_id: "203.0.113.10/32", name: "203.0.113.10/32", server: @db, addresses: [ "203.0.113.10/32" ],
                        data: { "firewall" => { "203.0.113.10" => { "enabled" => true, "rules" => [ { "sequence" => 0, "action" => "deny", "protocol" => "ipv4" } ] } } })
    assert_equal [ [ "Database", "5432/tcp", "open" ], [ "Web", "443/tcp", "allowed" ] ], ask("exposed_ports")["ports"].map { |entry| entry.values_at("server", "port", "firewall") }
    entry = ask("exposed_ports", show: "unfiltered")["ports"].sole
    assert_equal [ { "ip" => "203.0.113.10", "verdict" => "blocked" } ], entry["ovh_network_firewall"]
    assert_equal 1, ask("exposed_ports", port: 443)["total"]
    assert_equal 0, ask("exposed_ports", show: "unexpected")["total"]
    closed = ask("exposed_ports", categories: %w[firewall])
    assert_not_includes closed.to_json, "203.0.113.10"
  end

  test "the servers and the domains without a probe" do
    answer = ask("list_unmonitored")
    assert_equal %w[Backup Database], answer["servers_without_probe"]
    assert_equal %w[old.example.com wiki.apps.example.com], answer.dig("domains_without_probe", "results").map { |domain| domain["domain"] }
    assert_equal "front", answer.dig("domains_without_probe", "results").last["application"]
    assert_not_includes ask("list_unmonitored", categories: %w[extensions]).to_json, "example.com"
  end
end
