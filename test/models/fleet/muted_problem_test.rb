require "test_helper"

class MutedProblemTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { health("failed_units" => %w[nginx.service php-fpm.service], "ntp_synchronized" => false) }

  def server = servers(:web)

  def health(data)
    snapshot = server.inventory_snapshots.find_or_initialize_by(category: "health")
    snapshot.update!(status: "ok", data: data, collected_at: Time.current, checked_at: Time.current)
    server.reload.refresh_health!
  end

  def reasons = server.reload.health_reasons.map { |reason| [ reason["key"], reason.dig("params", "name") || reason.dig("params", "names") ].compact }

  def mute(key, **options) = MutedProblem.mute!(server, server.reload.health_reasons.find { |reason| reason["key"] == key }, user: users(:one), **options)

  test "seen: out of the health without a word in the journal, back and logged when its time is up" do
    assert_equal "warn", server.reload.health_status

    assert_no_difference -> { Activity.count } do
      mute("health.units_failed", days: 7)
      mute("health.clock", days: 1)
    end
    assert_equal [ "ok", [] ], [ server.reload.health_status, reasons ]

    travel 2.days
    assert_difference -> { Activity.of_kind(:health_warning).count }, 1 do
      2.times { MutedProblem.expire! }
    end
    assert_equal [ [ "health.clock" ] ], reasons
    assert_equal 2, server.muted_problems.count, "the units, one by one"
  end

  test "ignored: no end, a note required" do
    records = mute("health.clock")
    assert_equal [ "La raison doit être rempli(e)" ], records.sole.errors.full_messages
    assert_includes reasons, [ "health.clock" ]

    mute("health.clock", note: "  a container  ")
    travel 1.year
    MutedProblem.expire!
    server.refresh_health!
    assert_not_includes reasons, [ "health.clock" ]
    assert_equal "a container", server.muted_problems.sole.note
  end

  test "units are set aside one by one: another one failing is a new problem" do
    mute("health.units_failed", days: 7)

    assert_difference -> { Activity.of_kind(:health_warning).count }, 1 do
      health("failed_units" => %w[nginx.service php-fpm.service redis.service])
    end
    assert_equal [ [ "health.service_failed", "redis" ] ], reasons
  end

  test "a measure that moves is the same problem; a warning that turns critical comes back" do
    disk = ->(percent) { health("disks" => [ { "mount" => "/", "used_percent" => percent }, { "mount" => "/data", "used_percent" => 85 } ]) }
    disk.(82)
    MutedProblem.mute!(server, server.reload.health_reasons.find { |reason| reason["params"]["mount"] == "/" }, user: nil, days: 30)

    disk.(85)
    assert_equal [ "/data" ], server.reload.health_reasons.map { |reason| reason["params"]["mount"] }
    disk.(95)
    assert_equal [ [ "crit", "/" ], [ "warn", "/data" ] ], server.reload.health_reasons.map { |reason| [ reason["tone"], reason["params"]["mount"] ] }
  end

  test "containers and timers counted together are set aside by name" do
    names = %w[a b c d e f]
    docker = ->(list) do
      snapshot = server.inventory_snapshots.find_or_initialize_by(category: "docker")
      snapshot.update!(status: "ok", collected_at: Time.current, checked_at: Time.current, data: { "docker" => "ok", "containers" => list.map { |name| { "name" => name, "state" => "running", "health" => "unhealthy" } } })
      server.reload.refresh_health!
    end
    docker.(names)
    MutedProblem.mute!(server, server.reload.docker_reasons.sole, user: nil, days: 7)
    assert_equal "ok", server.reload.docker_status
    docker.(names + [ "g" ])
    assert_equal [ "health.container_unhealthy", "g" ], server.reload.docker_reasons.sole.then { |reason| [ reason["key"], reason["params"]["name"] ] }

    server.inventory_snapshots.create!(category: "scheduled_tasks", status: "ok", collected_at: Time.current, checked_at: Time.current,
                                       data: { "timers" => %w[certbot.timer backup.timer].map { |name| { "name" => name, "failed" => true } } })
    server.reload.refresh_health!
    mute("health.timers_failed", days: 7)
    assert_not(reasons.any? { |key, _| key.start_with?("health.timer") })
  end

  test "its events stay in the journal but are not notified" do
    channel = NotificationChannel.create!(name: "Ops", kind: "webhook", webhook_url: "https://hooks.example.com/x", activity_kinds: %w[service_failed monitor_down], group_minutes: 0)
    mute("health.units_failed", days: 7)
    MutedProblem.create!(server: server, subject: MutedProblem.identity_subject("integrations.uptime_kuma.health.monitor_down", { "name" => "web" }), reason: { "tone" => "crit" }, note: "old probe")

    sent = lambda do |kind, **data|
      activity = Activity.record!(kind, server: server, user: nil, **data)
      clear_enqueued_jobs
      NotifyActivityJob.perform_now(activity)
      enqueued_jobs.count { |job| job["job_class"] == "DeliverNotificationJob" }
    end
    assert_equal 0, sent.(:service_failed, service: "nginx")
    assert_equal 1, sent.(:service_failed, service: "redis")
    assert_equal 0, sent.(:monitor_down, monitor: "web")
    assert_equal 1, sent.(:monitor_down, monitor: "api")
    assert channel.reload
  end

  test "neither a refused key, nor ports, nor CVEs" do
    %w[health.key_refused health.ports_unexpected health.vulnerabilities health.image_vulnerabilities].each { |key| assert_not MutedProblem.mutable?("key" => key) }
    assert MutedProblem.mutable?("key" => "health.clock")
    assert_not MutedProblem.mutable?("text" => "an old reason")
  end

  def cve(name, image: nil, severity: "critical")
    server.server_vulnerabilities.create!(cve: name, origin: image ? "image" : "host", image: image, source: "debian", source_package: "openssl", packages: [ "libssl3" ], fixed_version: "3", severity: severity)
  end

  test "a CVE set aside no longer alerts on this server, a new one does; back once exploited" do
    AppSetting.current.update!(vulnerability_alert_severity: "high")
    health({})
    cve("CVE-2026-0001")
    servers(:db).server_vulnerabilities.create!(cve: "CVE-2026-0001", source: "debian", source_package: "openssl", fixed_version: "3", severity: "critical")
    server.refresh_health!
    assert_equal "crit", server.reload.health_status

    MutedProblem.mute!(server, MutedProblem.cve_reason(server, "CVE-2026-0001"), user: nil, note: "Not reachable")
    assert_equal "ok", server.reload.health_status
    assert_equal [ servers(:db).id ], VulnerabilityAlert.rows.pluck(:server_id)

    cve("CVE-2026-0002")
    server.refresh_health!
    assert_equal [ [ "health.vulnerability" ] ], reasons.map { |key, _| [ key ] }

    CveRating.create!(cve: "CVE-2026-0001", exploited: true)
    assert_equal 2, VulnerabilityAlert.rows(server.server_vulnerabilities).count
    MutedProblem.mute!(server, MutedProblem.cve_reason(server, "CVE-2026-0001"), user: nil, note: "Known as exploited")
    assert_equal [ "CVE-2026-0002" ], VulnerabilityAlert.rows(server.server_vulnerabilities).pluck(:cve)
    assert_nil MutedProblem.cve_reason(server, "CVE-2020-1")
  end

  test "an image set aside: neither its update nor its CVEs, until the time is up" do
    AppSetting.current.update!(vulnerability_alert_severity: "high", docker_alert_updates: true, docker_alert_vulnerabilities: true)
    images = %w[nginx:1.27 redis:7].map { |tag| { "id" => tag, "tags" => [ tag ], "reference" => tag, "used" => true, "digests" => [ "x@sha256:old" ] } }
    server.inventory_snapshots.find_or_initialize_by(category: "docker").update!(status: "ok", collected_at: Time.current, checked_at: Time.current, data: { "docker" => "ok", "containers" => [], "images" => images })
    %w[nginx redis].zip(%w[1.27 7]).each { |name, tag| ImageUpdate.create!(reference: "#{name}:#{tag}", registry: "docker.io", repository: name, tag: tag, remote_digest: "sha256:new") }
    cve("CVE-2026-0001", image: "nginx:1.27")
    counts = -> { server.reload.docker_reasons.to_h { |reason| [ reason["key"], reason["params"]["count"] ] } }
    server.reload.refresh_health!
    assert_equal({ "health.image_vulnerabilities" => 1, "health.images_to_update" => 2 }, counts.call)

    MutedProblem.mute!(server, MutedProblem.image_reason(server, "nginx:1.27"), user: nil, days: 7)
    assert_equal({ "health.images_to_update" => 1 }, counts.call)
    assert MutedProblem.cover?(Activity.record!(:image_update_available, server: server, user: nil, image: "nginx:1.27"))
    assert_not MutedProblem.cover?(Activity.record!(:image_update_available, server: server, user: nil, image: "redis:7"))
    assert_nil MutedProblem.image_reason(server, "mysql:8")

    travel 8.days
    MutedProblem.expire!
    assert_equal 2, counts.call["health.images_to_update"]
  end

  test "a CVE set aside that is matched again is not announced" do
    AppSetting.current.update!(vulnerability_alert_severity: "high")
    cve("CVE-2026-0001")
    cve("CVE-2026-0002")
    MutedProblem.mute!(server, MutedProblem.cve_reason(server, "CVE-2026-0001"), user: nil, days: 30)
    Vulnerabilities::Matcher.log_serious(server, %w[CVE-2026-0001 CVE-2026-0002])
    assert_equal %w[CVE-2026-0002], Activity.of_kind(:vulnerability_found).sole.data["cves"]
    assert_no_difference(-> { Activity.count }) { Vulnerabilities::Matcher.log_serious(server, %w[CVE-2026-0001]) }
  end

  test "the daily digest does not name its events" do
    mute("health.units_failed", days: 7)
    Activity.record!(:service_failed, server: server, user: nil, service: "nginx")
    Activity.record!(:service_failed, server: server, user: nil, service: "redis")
    text = NotificationDigest.new(from: 1.hour.ago, to: 1.minute.from_now).lines.join("\n")
    assert_includes text, "redis"
    assert_not_includes text, "nginx"
  end
end
