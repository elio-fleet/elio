require "test_helper"

class Inventory::HealthStatusTest < ActiveSupport::TestCase
  setup do
    @server = servers(:web)
    @server.update_columns(ssh_ok: true)
  end

  def health(name = :debian12, **overrides)
    data = Inventory::Collectors::Health.parse(file_fixture("inventory/health/#{name}.txt").read).merge(overrides.stringify_keys)
    @server.inventory_snapshots.create!(category: "health", status: "ok", data: data, collected_at: Time.current, checked_at: Time.current)
  end

  def os(id, version, name)
    @server.inventory_snapshots.create!(category: "os", status: "ok", data: { "id" => id, "version_id" => version, "name" => name },
                                        collected_at: Time.current, checked_at: Time.current)
  end

  def evaluate = Inventory::HealthStatus.evaluate(@server.reload)

  test "fixing one of several CVEs, timers or ports is not a new problem" do
    reason = ->(key, **params) { [ Inventory::HealthStatus.reason("warn", key, **params).to_h.as_json ] }
    news = ->(previous, current) { Inventory::HealthStatus.new_reasons(previous, current).size }

    assert_equal 0, news.(reason.(:vulnerabilities, count: 2), reason.(:vulnerability, cve: "CVE-2026-0002"))
    assert_equal 0, news.(reason.(:vulnerability, cve: "CVE-2026-0002"), reason.(:vulnerabilities, count: 2)), "new CVEs have their own event"
    assert_equal 1, news.([], reason.(:vulnerability, cve: "CVE-2026-0002"))
    assert_equal 0, news.(reason.(:timers_failed, count: 2, names_all: %w[a b]), reason.(:timer_failed, name: "b"))
    assert_equal 1, news.(reason.(:timer_failed, name: "b"), reason.(:timers_failed, count: 2, names_all: %w[a b]))
    ports = ->(*keys) { reason.(:ports_unexpected, count: keys.size, ports: keys.first(3).join(", "), names_all: keys) }
    assert_equal 0, news.(ports.("1/tcp", "2/tcp", "3/tcp", "4/tcp"), ports.("2/tcp", "3/tcp", "4/tcp"))
    assert_equal 0, news.(ports.("1/tcp", "2/tcp"), reason.(:port_unexpected, port: "2/tcp"))
    assert_equal 1, news.(ports.("1/tcp", "2/tcp"), reason.(:port_unexpected, port: "5/tcp"))
  end

  test "unknown before any health collection" do
    assert_equal Inventory::HealthStatus::Result.new(state: "unknown", reasons: []), evaluate
  end

  test "critical disk first, then the warnings" do
    health

    result = evaluate

    assert_equal "crit", result.state
    assert_equal [ [ "crit", "Disque / à 94\u00A0%" ], [ "warn", "fail2ban en échec" ] ], result.reasons.map { |reason| [ reason.tone, reason.text ] }
  end

  test "warnings: full inodes, reboot, clock, several failed services, high load" do
    health(:ubuntu2404, disks: [ { "mount" => "/", "used_percent" => 50, "inodes_used_percent" => 85 } ],
                        failed_units: %w[a.service b.service], load: [ 9.25, 1, 1 ])

    result = evaluate

    assert_equal "warn", result.state
    assert_equal [ "Inodes / à 85\u00A0%", "Charge 9,3 pour 4 processeurs", "Redémarrage requis", "a et b en échec", "Horloge non synchronisée" ],
                 result.reasons.map(&:text)
  end

  test "failed units by name, the others counted beyond three, in the reader's language" do
    health(:minimal, failed_units: %w[nginx.service mnt-backup.mount php8.3-fpm.service])
    reason = evaluate.reasons.sole
    assert_equal "nginx, mnt-backup.mount et php8.3-fpm en échec", reason.text
    assert_equal "nginx, mnt-backup.mount, and php8.3-fpm failed", I18n.with_locale(:en) { Inventory::HealthStatus.text(reason.to_h.deep_stringify_keys) }

    servers(:web).inventory_snapshots.where(category: "health").delete_all
    health(:minimal, failed_units: %w[a.service b.socket c.service d.service e.service])
    assert_equal [ "a, b.socket et 3 autres en échec" ], evaluate.reasons.map(&:text)
  end

  test "package lists not refreshed for 30 days: the updates cannot be trusted, unless the system is no longer supported" do
    snapshot = health(:minimal, package_lists_at: 29.days.ago.utc.iso8601)
    assert_equal "ok", evaluate.state

    snapshot.update!(data: snapshot.data.merge("package_lists_at" => 507.days.ago.utc.iso8601))
    reason = evaluate.reasons.sole
    assert_equal [ "warn", "Listes de paquets pas actualisées depuis 507 jours : des mises à jour peuvent manquer" ], [ reason.tone, reason.text ]
    assert_equal [ "Voir la santé", "/servers/#{@server.id}?tab=overview#server-health-details" ], AttentionList.action_for(@server, reason.to_h)
    assert_empty Inventory::HealthStatus.new_reasons([ reason.to_h ], [ Inventory::HealthStatus.reason("warn", :package_lists_old, count: 508).to_h ]), "the same problem the next day"

    os("debian", "9", "Debian GNU/Linux 9")
    assert_equal [ "health.unsupported" ], evaluate.reasons.map(&:key)
  end

  test "ok when every value is below the thresholds" do
    health(:minimal)
    assert_equal [ "ok", [] ], evaluate.to_h.values_at(:state, :reasons)
  end

  test "thresholds come from the settings" do
    health(:minimal, memory: { "used_percent" => 85 })
    assert_equal "ok", evaluate.state

    AppSetting.current.update!(health_memory_warn: 80)
    assert_equal [ "Mémoire à 85\u00A0%" ], evaluate.reasons.map(&:text)
  end

  test "processes killed for lack of memory in the last 24 hours" do
    health(:minimal, oom_kill_events: [ { "at" => 25.hours.ago.utc.iso8601, "count" => 4 }, { "at" => 2.hours.ago.utc.iso8601, "count" => 1 },
                                        { "at" => 10.minutes.ago.utc.iso8601, "count" => 2 } ])

    assert_equal [ "warn", [ "3 processus tués faute de mémoire en 24 h" ] ], [ evaluate.state, evaluate.reasons.map(&:text) ]
    assert_equal "3 processes killed for lack of memory in 24 h", I18n.with_locale(:en) { evaluate.reasons.sole.text }

    travel 23.hours
    assert_equal [ "2 processus tués faute de mémoire en 24 h" ], evaluate.reasons.map(&:text)
    travel 1.hour
    assert_equal [ "ok", [] ], evaluate.to_h.values_at(:state, :reasons)
  end

  test "a system past its end of support needs attention" do
    health(:minimal)
    os("debian", "10", "Debian GNU/Linux 10 (buster)")

    assert_equal [ "warn", [ "Debian GNU/Linux 10 (buster) n'est plus supporté" ] ], [ evaluate.state, evaluate.reasons.map(&:text) ]
  end

  test "a refused Elio key is critical" do
    @server.update_columns(ssh_ok: false)

    assert_equal [ "crit", [ "Clé Elio refusée : inventaire impossible" ] ], [ evaluate.state, evaluate.reasons.map(&:text) ]
  end

  test "a reason is stored as a key and written in the reader's language" do
    reason = Inventory::HealthStatus.reason("warn", :disk, percent: 83, mount: "/var").to_h
    assert_equal({ "tone" => "warn", "key" => "health.disk", "params" => { "percent" => 83, "mount" => "/var" } }, reason)

    assert_equal "Disque /var à 83\u00A0%", Inventory::HealthStatus.text(reason)
    assert_equal "Disk /var at 83%", I18n.with_locale(:en) { Inventory::HealthStatus.text(reason) }
    load = Inventory::HealthStatus.reason("warn", :load, load: 8.5, count: 4).to_h
    assert_equal "Charge 8,5 pour 4 processeurs", Inventory::HealthStatus.text(load)
    assert_equal "Load 8.5 for 4 processors", I18n.with_locale(:en) { Inventory::HealthStatus.text(load) }
  end

  test "a reason stored before the translations is still read" do
    assert_equal "Redémarrage requis", Inventory::HealthStatus.text({ "tone" => "warn", "text" => "Redémarrage requis" })
  end

  test "the thresholds of the server come before those of its groups and of the settings" do
    health
    server_groups(:production).update!(health_thresholds: { "disk_crit" => "96" })
    assert_equal [ [ "warn", "Disque / à 94 %" ], [ "warn", "fail2ban en échec" ] ], evaluate.reasons.map { |reason| [ reason.tone, reason.text ] }

    @server.update!(health_thresholds: { "disk_warn" => "95" })
    assert_equal [ "fail2ban en échec" ], evaluate.reasons.map(&:text)
  end

  test "a server in several groups takes the strictest threshold" do
    health(:minimal, memory: { "used_percent" => 75.0 })
    @server.server_groups << server_groups(:staging)
    server_groups(:production).update!(health_thresholds: { "memory_warn" => "70" })
    server_groups(:staging).update!(health_thresholds: { "memory_warn" => "85" })

    assert_equal [ [ "warn", "Mémoire à 75 %" ] ], evaluate.reasons.map { |reason| [ reason.tone, reason.text ] }
  end

  test "the inodes and the swap have thresholds of their own, the swap watched only once set" do
    health(:minimal, disks: [ { "mount" => "/", "used_percent" => 50, "inodes_used_percent" => 85 } ], swap: { "total" => 1024, "used_percent" => 70.4 })
    assert_equal [ "Inodes / à 85 %" ], evaluate.reasons.map(&:text)

    AppSetting.current.update!(health_inodes_warn: 90, health_inodes_crit: 95, health_swap_warn: 50, health_swap_crit: 70)
    assert_equal [ [ "crit", "Swap à 70 %" ] ], evaluate.reasons.map { |reason| [ reason.tone, reason.text ] }
  end

  test "load and memory count once beyond their threshold for the sustained minutes" do
    AppSetting.current.update!(health_sustained_minutes: 10)
    health(:minimal, memory: { "used_percent" => 92.0 }, load: [ 2.5, 1, 1 ], cpus: 1, disks: [ { "mount" => "/", "used_percent" => 85 } ])
    assert_equal [ "Disque / à 85 %" ], evaluate.reasons.map(&:text), "a disk counts at once, a first peak does not"

    @server.health_samples.create!(collected_at: 15.minutes.ago, memory_percent: 93, load_percent: 260)
    @server.health_samples.create!(collected_at: 5.minutes.ago, memory_percent: 91, load_percent: 150)
    @server.health_samples.create!(collected_at: Time.current, memory_percent: 92, load_percent: 250)
    assert_equal [ "Disque / à 85 %", "Mémoire à 92 %" ], evaluate.reasons.map(&:text), "the load fell below in between"

    @server.health_samples.create!(collected_at: 5.minutes.ago, memory_percent: 40)
    assert_equal [ "Disque / à 85 %" ], evaluate.reasons.map(&:text)
  end
end
