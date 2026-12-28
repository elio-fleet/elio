require "test_helper"

# What must never happen, whatever the tool: a secret in an answer, a write,
# a connection to a server. Each tool is asked with a fleet full of secrets.
class Assistant::SafetyTest < ActiveSupport::TestCase
  include AssistantHelpers
  include UptimeKumaHelpers
  include OvhHelpers
  include GandiHelpers
  include CoolifyHelpers
  include StubHelpers

  CANARY = "hunter2canary"
  # The tools that need an argument; a new one without its line here fails.
  ARGUMENTS = { "get_server" => { server: "Web" }, "health_history" => { server: "Web" }, "find" => { text: "shop" }, "search_packages" => { name: "openssl" },
                "get_vulnerability" => { cve: "CVE-2026-0001" }, "server_firewall" => { server: "Web" } }.freeze

  setup do
    @web = servers(:web)
    enable_uptime_kuma(url: "https://bob:#{CANARY}@uptime.example.test")
    enable_ovh
    enable_gandi
    @coolify = enable_coolify("tok-#{CANARY}").connections.sole
    Integration.find_each { |integration| integration.update!(secrets: integration.secrets.to_h.transform_values { CANARY }, last_error: "refused token=#{CANARY}") }
    leaks = { "command" => "backup.sh --password=#{CANARY}", "description" => "run with TOKEN=#{CANARY}", "url" => "https://bob:#{CANARY}@example.com/" }

    inventory!(@web, "health", { "load_percent" => 3, "failed_units" => [ "backup.service" ], "failed_units_details" => [ { "name" => "backup.service", "description" => leaks["description"] } ] })
    inventory!(@web, "services", { "units" => [ { "name" => "a.service", "active" => "active", "description" => leaks["description"] } ] })
    inventory!(@web, "scheduled_tasks", { "cron" => [ { "source" => "/etc/crontab", "user" => "root", "schedule" => "0 3 * * *", "command" => leaks["command"] } ],
                                          "timers" => [ { "name" => "a.timer", "schedules" => [], "description" => leaks["description"] } ] })
    inventory!(@web, "docker", { "docker" => "ok", "images" => [], "containers" => [ { "name" => "shop", "image" => "#{leaks["url"]}shop:1", "image_id" => "x", "state" => "running" } ] })
    inventory!(@web, "ports", { "ports" => [], "firewall" => { "tool" => "ufw", "active" => true, "allowed" => [ { "rule" => "22/tcp", "comment" => leaks["command"] } ] } })
    @web.update_columns(health_status: "warn", health_reasons: [ reason("health.service_failed", name: "TOKEN=#{CANARY}") ])
    Inventory::Package.create!(server: @web, name: "openssl", version: "1", manager: "dpkg", available_version: "2")
    ServerVulnerability.create!(server: @web, source: "debian", cve: "CVE-2026-0001", source_package: "openssl", severity: "high", fixed_version: "2")
    @web.notes.create!(user: users(:one), body: leaks.values.join("\n"))
    Activity.record!(:scheduled_task_removed, server: @web, user: nil, task: leaks["command"])
    Activity.record!(:integration_sync_failed, user: nil, integration_label: "OVH", error: "refused token=#{CANARY}")
    UptimeKumaMonitor.create!(monitor_id: "1", name: "Push", url: "https://uptime.example.test/api/push/#{CANARY}", server: @web)
    OvhResource.create!(kind: "vps", external_id: "vps-1", name: "vps-1", server: @web, data: { "offer" => "x", "consumer_key" => CANARY })
    CoolifyResource.create!(connection: @coolify, kind: "application", uuid: "a1", name: "api", status: "running", server: @web,
                            data: { "git_repository" => leaks["url"], "deployments" => [ { "status" => "failed", "message" => leaks["command"] } ] })
    @token = users(:one).access_tokens.create!(name: "Laptop", lifetime: 30)
    @web.account_snapshots.create!(unix_user: "root", read_at: Time.current, content: "environment=\"TOKEN=#{CANARY}\",command=\"run --password=#{CANARY}\" #{public_keys(:alice).content}")
  end

  test "no tool gives a secret, writes to the database or reaches a server" do
    writes = []
    stub_method_until_teardown(Net::SSH, :start, ->(*) { flunk "a tool opened an SSH connection" })
    watcher = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| writes << event.payload[:sql] if event.payload[:sql].match?(/\A\s*(INSERT|UPDATE|DELETE)/i) }

    secrets = [ CANARY, SshKey.first.private_key, users(:one).encrypted_password, public_keys(:alice).content.split[1], @token.digest, @token.plain_token ]
    Assistant::Endpoint.tools(Assistant::CATEGORIES, base_url: "https://elio.example").each do |tool|
      answer = ask(tool.name_value, **ARGUMENTS.fetch(tool.name_value, {}))
      assert_kind_of Hash, answer, "#{tool.name_value} refused: #{answer}"
      secrets.each { |secret| assert_not_includes answer.to_json, secret, tool.name_value }
    end
    assert_empty writes
  ensure
    ActiveSupport::Notifications.unsubscribe(watcher)
  end

  test "with every category off, nothing but the machines comes out" do
    @web.update_columns(ip_addresses: [ "203.0.113.7" ])
    inventory!(@web, "os", { "hostname" => "web.internal.example" })
    tools = Assistant::Endpoint.tools([], base_url: "https://elio.example").map(&:name_value)
    assert_equal %w[fleet_overview find list_servers get_server health_history], tools
    texts = tools.map { |tool| ask(tool, categories: [], **ARGUMENTS.fetch(tool, {})).to_json }.join
    [ "203.0.113.7", "web.internal", "openssl", "backup", "CVE-", "shop", "Alice" ].each { |hidden| assert_not_includes texts, hidden }
  end

  test "with the addresses off, no tool gives one away" do
    address = "203.0.113.7"
    @web.update_columns(ip_addresses: [ address ])
    registry = "#{address}:5000/shop:1"
    @web.inventory_snapshots.where(category: %w[docker services]).delete_all
    inventory!(@web, "docker", { "docker" => "ok", "images" => [], "containers" => [ { "name" => "shop", "image" => registry, "image_id" => "x", "state" => "running",
                                                                                          "ports" => [ { "address" => address, "host" => "80" } ] } ] })
    inventory!(@web, "services", { "units" => [ { "name" => "vpn.service", "active" => "active", "description" => "Tunnel to #{address}" } ] })
    inventory!(@web, "network", { "routes" => [ "default via #{address}" ] })
    Inventory::Package.where(name: "openssl").update_all(origin: "http://#{address}/debian")
    ServerVulnerability.create!(server: @web, source: "debian", origin: "image", image: registry, cve: "CVE-2026-0001", source_package: "openssl", severity: "high", fixed_version: "2")
    @web.notes.create!(user: users(:one), body: "moved from #{address}")

    categories = Assistant::CATEGORIES - %w[addresses]
    Assistant::Endpoint.tools(categories, base_url: "https://elio.example").map(&:name_value).each do |tool|
      assert_not_includes ask(tool, categories: categories, **ARGUMENTS.fetch(tool, {})).to_json, address, tool
    end
    assert_not_includes ask("list_vulnerabilities", categories: categories, origin: "image").to_json, address
    assert_not_includes ask("list_vulnerabilities", categories: categories, origin: "image", by: "cve").to_json, address
  end
end
