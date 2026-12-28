require "test_helper"

class Assistant::SecurityToolsTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup do
    @web, @db = servers(:web), servers(:db)
  end

  def cve!(server, cve, package, severity, fixed: nil, **attributes)
    ServerVulnerability.create!(server: server, source: "debian", cve: cve, source_package: package, packages: [ package ], installed_version: "1.0", fixed_version: fixed, severity: severity, **attributes)
  end

  def key_line(comment) = "ssh-ed25519 #{Base64.strict_encode64([ 11 ].pack("N") + "ssh-ed25519" + [ 32 ].pack("N") + Digest::SHA256.digest(comment))} #{comment}"

  test "the vulnerabilities are listed by package to update or by CVE, fixable first" do
    cve!(@web, "CVE-2026-0001", "openssl", "critical", fixed: "1.1")
    cve!(@db, "CVE-2026-0001", "openssl", "critical", fixed: "1.1")
    cve!(@web, "CVE-2026-0002", "openssl", "low", fixed: "1.2")
    cve!(@web, "CVE-2026-0003", "zlib", "critical")
    cve!(@web, "CVE-2026-0004", "musl", "high", origin: "image", image: "shop:1")
    CveRating.create!(cve: "CVE-2026-0002", score: 3.1, epss: 0.42, exploited: true)

    by_package = ask("list_vulnerabilities")
    assert_equal [ 3, 2 ], by_package.values_at("cve_count", "fixable_cve_count")
    assert_equal [ "openssl", 2, "1.2", %w[Database Web] ], by_package["packages"].first.values_at("package", "cve_count", "fixed_in", "servers")

    assert_equal %w[CVE-2026-0001 CVE-2026-0002 CVE-2026-0003], ask("list_vulnerabilities", by: "cve")["cves"].map { |cve| cve["cve"] }
    exploited = ask("list_vulnerabilities", by: "cve", exploited: true)["cves"].sole
    assert_equal [ "CVE-2026-0002", 3.1, 0.42, true ], exploited.values_at("cve", "score", "epss", "exploited")
    assert_equal [ "shop:1" ], ask("list_vulnerabilities", origin: "image")["packages"].map { |package| package["image"] }
    assert_match(/not shared/, ask("list_vulnerabilities", origin: "image", categories: %w[vulnerabilities]))
  end

  test "a CVE tells the servers it touches and how to fix it, an unknown one is refused" do
    cve!(@web, "CVE-2026-0001", "openssl", "critical", fixed: "1.1")
    cve!(@db, "CVE-2026-0001", "musl", "critical", origin: "image", image: "shop:1", fixed: "1.1")
    ScoreProvider.all_providers
    CveScore.create!(cve: "CVE-2026-0001", provider_key: "nvd", score: 9.8, severity: "critical", fetched_at: Time.current, data: { "references" => [ { "url" => "https://www.debian.org/security/2026/dsa-1", "kind" => "advisory" } ] })
    @web.muted_problems.create!(subject: MutedProblem.item_subject("cve", "CVE-2026-0001"), reason: reason("health.cve"), note: "waiting for Monday")

    answer = ask("get_vulnerability", cve: "cve-2026-0001")
    assert_equal %w[Database Web], answer["servers"].map { |server| server["name"] }
    assert_match(/apt-get update/, answer["servers"].last.dig("fixes", 0, "commands").to_s)
    assert_equal "waiting for Monday", answer["servers"].last.dig("set_aside", "note")
    assert_equal [ 9.8 ], answer["scores"].map { |score| score["score"] }
    assert_equal [ "https://www.debian.org/security/2026/dsa-1" ], answer["references"]

    closed = ask("get_vulnerability", cve: "CVE-2026-0001", categories: %w[vulnerabilities])
    assert_equal [ "Web" ], closed["servers"].map { |server| server["name"] }
    assert_not_includes closed.to_json, "Monday"
    assert_match(/does not know CVE-2020-1/, ask("get_vulnerability", cve: "CVE-2020-1"))
  end

  test "the firewall of a server tells its ports, rules and suggestions, without what the other categories hide" do
    SshSource.create!(name: "Office", cidr: "198.51.100.0/24")
    inventory!(@web, "ports", { "ports" => [], "firewall" => { "tool" => "ufw", "active" => true, "default_incoming" => "deny",
                                                               "allowed" => [ { "rule" => "22/tcp", "from" => "203.0.113.9" } ] } })
    inventory!(@web, "services", { "units" => [], "containers" => [ { "name" => "shop-front", "state" => "running", "ports" => "0.0.0.0:80->80/tcp" } ] })

    answer = ask("server_firewall", server: "Web")
    port = answer["ports"].find { |candidate| candidate["port"] == "80/tcp" }
    assert_equal [ "public", "docker", "shop-front" ], port.values_at("scope", "firewall", "container")
    assert_equal [ { "rule" => "22/tcp", "from" => "203.0.113.9" } ], answer.dig("firewall", "allowed")
    assert_equal [ { "name" => "Office", "address" => "198.51.100.0/24" } ], answer["ssh_allowed_from"]
    assert_includes answer["suggested_ufw_rules"], "ufw enable"

    closed = ask("server_firewall", server: "Web", categories: %w[firewall])
    assert_equal "[address hidden]", closed.dig("firewall", "allowed", 0, "from")
    [ "203.0.113.9", "198.51.100", "shop-front" ].each { |hidden| assert_not_includes closed.to_json, hidden }
  end

  test "a server whose ports were never read says so" do
    assert_equal "never_collected", ask("server_firewall", server: "Database").dig("reading", "status")
  end

  test "the SSH accesses tell whose key is where, never the key" do
    alice, bob, stranger = key_line("alice@laptop"), key_line("bob@old"), key_line("who@knows")
    known = PublicKey.create!(name: "Alice laptop", content: alice)
    ToleratedKey.create!(fingerprint: AuthorizedKey.parse(bob).sole.fingerprint, name: "Bob", reason: "old backup")
    @web.account_snapshots.create!(unix_user: "root", read_at: 1.hour.ago, content: [ "from=\"203.0.113.9\",no-pty #{alice}", bob, stranger ].join("\n"))
    @web.temporary_accesses.create!(unix_user: "root", key_blob: alice.split[1], fingerprint: known.fingerprint, expires_at: 1.hour.from_now)

    answer = ask("list_ssh_access", server: "Web")
    assert_equal %w[keyring tolerated unknown], answer["accesses"].map { |access| access["known_as"] }
    assert_equal [ "Alice laptop", "root", [ "from=203.0.113.9", "no-pty" ] ], answer["accesses"].first.values_at("name", "account", "restrictions")
    assert answer["accesses"].first["ends_at"]
    [ alice, bob, stranger ].each { |line| assert_not_includes answer.to_json, line.split[1] }

    assert_equal [ "who@knows" ], ask("list_ssh_access", show: "unknown")["accesses"].map { |access| access["comment_in_file"] }
    assert_equal [ "Alice laptop" ], ask("list_ssh_access", show: "temporary")["accesses"].map { |access| access["name"] }
    assert_equal 1, ask("list_ssh_access", key: "alice")["total"]
    assert_equal 3, ask("list_ssh_access", show: "root")["total"]
    assert_includes ask("list_ssh_access")["servers_never_read"], "Database"
    assert_not_includes ask("list_ssh_access", categories: %w[ssh_access]).to_json, "203.0.113.9"
  end

  test "when the SSH sources leave Elio out, the suggested rules keep its access and the answer says so" do
    inventory!(@web, "ports", { "listening" => [], "firewall" => { "tool" => "ufw", "active" => true } })
    inventory!(@web, "network", { "elio_address" => "203.0.113.5" })
    SshSource.create!(name: "Office", cidr: "192.0.2.0/24")

    answer = ask("server_firewall", server: "Web")
    assert_equal true, answer["elio_not_in_ssh_allowed_from"]
    assert_match(/allow from 203\.0\.113\.5 /, answer["suggested_ufw_rules"])
  end
end
