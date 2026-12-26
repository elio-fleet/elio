require "test_helper"

class SidebarCountsTest < ActiveSupport::TestCase
  setup { Server.update_all(docker_status: nil, health_reasons: []) }

  def figures(count) = [ count.value, count.tone ]

  test "servers: the unreachable ones in red, else the total" do
    Server.update_all(reachable: true)
    assert_equal [ 3, nil, "3 serveurs" ], SidebarCounts.new.servers.to_h.values
    servers(:web).update_columns(reachable: false)
    assert_equal [ 1, :crit, "1 serveur injoignable sur 3" ], SidebarCounts.new.servers.to_h.values
  end

  test "temporary accesses: those under way, not coloured" do
    TemporaryAccess.delete_all
    assert_nil SidebarCounts.new.temporary_accesses
    access = { server: servers(:web), unix_user: "deploy", key_blob: "x", fingerprint: "SHA256:x", expires_at: 1.hour.from_now }
    TemporaryAccess.create!(access)
    TemporaryAccess.create!(access.merge(fingerprint: "SHA256:y", ended_at: 1.minute.ago))
    assert_equal [ 1, nil, "1 accès temporaire en cours" ], SidebarCounts.new.temporary_accesses.to_h.values
  end

  test "vulnerabilities: the distinct fixable CVEs of the servers from the alert severity, in red" do
    ServerVulnerability.delete_all
    [ servers(:web), servers(:backup) ].each do |server|
      server.server_vulnerabilities.create!(origin: "host", source: "debian", cve: "CVE-2024-6387", source_package: "openssh", installed_version: "1", fixed_version: "2", severity: "high")
    end
    servers(:web).server_vulnerabilities.create!(origin: "host", source: "debian", cve: "CVE-2024-1", source_package: "x", installed_version: "1", fixed_version: nil, severity: "critical")
    servers(:web).server_vulnerabilities.create!(origin: "image", source: "debian", image: "nginx:1", cve: "CVE-2024-2", source_package: "y", installed_version: "1", fixed_version: "2", severity: "critical")

    assert_equal [ 1, :crit ], figures(SidebarCounts.new.vulnerabilities)
    assert_nil SidebarCounts.new(settings: AppSetting.current.tap { |s| s.vulnerability_alert_severity = "none" }).vulnerabilities
  end

  test "vulnerabilities: nothing when there is none" do
    ServerVulnerability.delete_all
    assert_nil SidebarCounts.new.vulnerabilities
  end

  test "docker: critical servers in red first, else the servers to watch in orange" do
    assert_nil SidebarCounts.new.docker
    servers(:web).update_columns(docker_status: "warn")
    assert_equal [ 1, :warn ], figures(SidebarCounts.new.docker)
    servers(:backup).update_columns(docker_status: "crit")
    assert_equal [ 1, :crit ], figures(SidebarCounts.new.docker)
  end

  test "scheduled tasks: the servers with a failed or late timer, in orange" do
    assert_nil SidebarCounts.new.scheduled_tasks
    servers(:web).update_columns(health_reasons: [ { "tone" => "warn", "key" => "health.timer_failed", "params" => { "name" => "certbot" } } ])
    servers(:backup).update_columns(health_reasons: [ { "tone" => "warn", "key" => "health.reboot_required", "params" => {} } ])

    assert_equal [ 1, :warn ], figures(SidebarCounts.new.scheduled_tasks)
  end
end
