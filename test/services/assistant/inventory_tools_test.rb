require "test_helper"

class Assistant::InventoryToolsTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup do
    @web, @db = servers(:web), servers(:db)
  end

  def package!(server, name, version, **attributes) = Inventory::Package.create!(server: server, name: name, version: version, manager: "dpkg", **attributes)

  test "a package is found with its versions and the servers that have each, the exact name first" do
    inventory!(@web, "packages", {})
    package!(@web, "libopenssl-perl", "1.0")
    package!(@web, "openssl", "3.0.11", origin: "Debian/bookworm", available_version: "3.0.15", security: true)
    package!(@db, "openssl", "3.0.15", origin: "Debian/bookworm")
    Inventory::Package.create!(server: @db, name: "openssl-image", version: "1", manager: "docker")

    answer = ask("search_packages", name: "openssl")
    assert_equal %w[openssl libopenssl-perl], answer["packages"].map { |package| package["name"] }
    old, new = answer["packages"].first["versions"]
    assert_equal [ "3.0.11", "3.0.15", true, [ "Web" ] ], old.values_at("version", "update_to", "security_update", "servers")
    assert_equal [ "3.0.15", [ "Database" ] ], new.values_at("version", "servers")
    assert_equal 1, answer.dig("reading", "servers_read")
    assert_includes answer.dig("reading", "servers_never_read"), "Database"
    assert_equal 1, ask("search_packages", name: "openssl", server: "Database")["total"]
  end

  test "the pending updates put the security ones first, with the command of one server" do
    @web.update_columns(username: "deploy")
    package!(@web, "bash", "5.2", available_version: "5.3")
    package!(@web, "openssl", "3.0.11", available_version: "3.0.15", security: true)
    package!(@web, "curl", "8.0")
    package!(@db, "bash", "5.1", available_version: "5.3")

    fleet = ask("pending_updates")
    assert_equal %w[openssl bash], fleet["updates"].map { |update| update["name"] }
    assert_equal [ 2, 2 ], [ fleet["servers_to_update"], fleet["updates"].last["versions"].size ]
    assert_not fleet.key?("command")
    assert_equal "sudo apt-get install --only-upgrade openssl", ask("pending_updates", server: "Web", security_only: true)["command"]
  end

  test "the services are listed with the failed ones first, and one state or text" do
    inventory!(@web, "services", { "units" => [
      { "name" => "ssh.service", "active" => "active", "sub" => "running", "enabled" => "enabled", "type" => "notify", "description" => "OpenSSH server" },
      { "name" => "nginx.service", "active" => "inactive", "sub" => "dead", "enabled" => "enabled", "type" => "forking" },
      { "name" => "shop.service", "active" => "failed", "sub" => "failed", "enabled" => "enabled", "type" => "simple" }
    ] })
    assert_equal [ %w[shop.service failed], %w[nginx.service stopped], %w[ssh.service active] ], ask("list_services", server: "web")["units"].map { |unit| unit.values_at("name", "state") }
    assert_equal [ "nginx.service" ], ask("list_services", state: "stopped")["units"].map { |unit| unit["name"] }
    assert_equal [ "ssh.service" ], ask("list_services", search: "openssh")["units"].map { |unit| unit["name"] }
  end

  test "the scheduled tasks tell the schedule in words and the last run, without the secrets of the commands" do
    inventory!(@web, "scheduled_tasks", {
      "cron" => [ { "source" => "/etc/crontab", "user" => "root", "schedule" => "0 3 * * *", "command" => "/opt/backup.sh --password=hunter2" } ],
      "periodic" => [ { "period" => "daily", "name" => "logrotate" } ], "user_crontabs" => "unreadable",
      "timers" => [ { "name" => "certbot.timer", "unit" => "certbot.service", "active" => "active", "schedules" => [ "OnCalendar=daily" ], "last_at" => 1.day.ago.iso8601, "result" => "exit-code", "exit_status" => 1, "failed" => true } ]
    })
    answer = ask("list_scheduled_tasks")
    timer, cron, periodic = answer["tasks"]
    assert_equal [ "certbot.timer", "failed", 1 ], timer.values_at("name", "state", "exit_status")
    assert_equal [ "/opt/backup.sh --password=[hidden]", "0 3 * * *", "root" ], cron.values_at("command", "schedule", "user")
    assert_match(/3:00|03:00/, cron["when"])
    assert_equal %w[logrotate daily], periodic.values_at("name", "schedule")
    assert_equal [ "Web" ], answer["servers_with_unreadable_user_crontabs"]

    assert_equal 1, ask("list_scheduled_tasks", search: "backup.sh")["total"]
    assert_equal 0, ask("list_scheduled_tasks", search: "hunter")["total"], "a search must not confirm a hidden secret"
    assert_equal [ "certbot.timer" ], ask("list_scheduled_tasks", state: "failed")["tasks"].map { |task| task["name"] }
  end

  test "the containers are listed in trouble first, with the newer version of their image" do
    inventory!(@web, "docker", { "docker" => "ok", "containers" => [
      { "name" => "proxy", "image" => "nginx:1.27.3", "image_id" => "sha256:a", "state" => "running", "ports" => [ { "address" => "203.0.113.7", "port" => 443, "target" => "443/tcp", "exposure" => "one" } ] },
      { "name" => "shop", "image" => "shop:1", "image_id" => "sha256:b", "state" => "running", "health" => "unhealthy", "docker_socket" => true,
        "ports" => [ { "address" => "0.0.0.0", "port" => 80, "target" => "80/tcp", "exposure" => "all" } ] }
    ], "images" => [ { "id" => "sha256:a", "tags" => [ "nginx:1.27.3" ], "digests" => [] }, { "id" => "sha256:b", "tags" => [ "shop:1" ], "digests" => [] } ] })
    inventory!(@db, "docker", { "docker" => "unreadable", "containers" => [], "images" => [] })
    ImageUpdate.create!(reference: "nginx:1.27.3", registry: "docker.io", repository: "library/nginx", tag: "1.27.3", latest_patch: "1.27.5", checked_at: 1.hour.ago)

    answer = ask("list_containers")
    assert_equal %w[shop proxy], answer["containers"].map { |container| container["name"] }
    assert_equal "1.27.5", answer["containers"].last.dig("newer_image", "version")
    assert_not answer["containers"].first.key?("newer_image")
    assert_equal [ "Database" ], answer["servers_where_docker_is_unreadable"]
    { "trouble" => "shop", "host_access" => "shop", "public" => "shop", "updates" => "proxy" }.each do |show, name|
      assert_equal [ name ], ask("list_containers", show: show)["containers"].map { |container| container["name"] }, show
    end
    assert_not_includes ask("list_containers", categories: %w[docker]).to_json, "203.0.113.7"
  end
end
