require "test_helper"

class Integrations::OvhTest < ActiveSupport::TestCase
  include StubHelpers
  include OvhHelpers

  setup do
    servers(:web).update_columns(ip_addresses: [ "203.0.113.10", "10.8.0.10" ])
    servers(:web).inventory_snapshots.create!(category: "os", status: "ok", data: { "hostname" => "web.example.com" }, collected_at: Time.current, checked_at: Time.current)
    @integration = enable_ovh
  end

  test "registered, with its automation" do
    assert_equal "Integrations::Ovh", Integration.registry["ovh"]
    assert Automation.all_kinds.find { |automation| automation.kind == "ovh_sync" }.available?
  end

  test "fetch reads every chosen product" do
    fake_ovh
    resources = Integrations::Ovh::Fetch.new(Integrations::Ovh.client(@integration), products: Integrations::Ovh::Fetch::PRODUCTS).call
    by_kind = resources.group_by(&:kind)

    assert_equal %w[dedicated dns_record instance ip vps], by_kind.keys.sort
    block = by_kind["ip"].find { |resource| resource.name == "203.0.113.10/32" }
    assert_equal({ "203.0.113.10" => "web.example.com" }, block.data["reverse"])
    assert_equal [ 0, 1, 19 ], block.data.dig("firewall", "203.0.113.10", "rules").map { _1["sequence"] }
    assert_equal true, block.data.dig("mitigation", "203.0.113.10", "auto")
    assert_equal [ "www.example.com", "old.example.com", "app.example.com" ], by_kind["dns_record"].map(&:name)
    assert_equal [ "203.0.113.10" ], by_kind["dns_record"].first.addresses
    assert_equal [], by_kind["dns_record"].last.addresses, "a CNAME has no address"
    dedicated = by_kind["dedicated"].sole
    assert_equal [ "web.example.com", "Advance-1", "gra3", false ], [ dedicated.name, *dedicated.data.values_at("offer", "datacenter", "renew_automatic") ]
    assert_equal 10.days.from_now.to_date, dedicated.expires_at
    assert_equal [ "10.1.2.3", "192.0.2.50" ], by_kind["instance"].sole.addresses
  end

  test "fetch only what is chosen, and only the chosen zones" do
    fake_ovh
    resources = Integrations::Ovh::Fetch.new(Integrations::Ovh.client(@integration), products: %w[dns], zones: %w[other.com]).call
    assert_empty resources
    assert(@ovh_requests.none? { |url, _| url.include?("/ip") || url.include?("/vps") })
  end

  test "sync attaches the resources to the servers" do
    fake_ovh
    summary = @integration.sync!
    assert_equal "1 instance, 1 dédié, 1 VPS, 2 blocs IP, 3 enregistrements DNS ; 1 service non rattaché", summary

    find = ->(kind, name) { OvhResource.find_by!(kind: kind, name: name) }
    assert_equal [ servers(:web), "address", "203.0.113.10" ], find.("dedicated", "web.example.com").then { [ _1.server, _1.matched_by, _1.matched_address ] }
    assert_equal [ servers(:web), "address" ], find.("ip", "203.0.113.10/32").then { [ _1.server, _1.matched_by ] }
    dns = ->(name) { DnsRecord.of_source("ovh").find_by!(name: name) }
    assert_equal [ servers(:web), "address" ], dns.("www.example.com").then { [ _1.server, _1.matched_by ] }
    assert_equal [ servers(:web), "cname" ], dns.("app.example.com").then { [ _1.server, _1.matched_by ] }
    assert_nil dns.("old.example.com").server
    assert_not OvhResource.exists?(kind: "dns_record"), "the DNS records are in the DNS of the fleet"
    assert_equal [ servers(:db), "name" ], find.("instance", "Database").then { [ _1.server, _1.matched_by ] }
    assert_nil find.("vps", "Staging").server
    assert_nil find.("ip", "198.51.100.7/32").server
  end

  test "an IP block routed to an attached service, and manual links" do
    routes = ovh_account
    routes["/ip"] << "198.51.100.8/32"
    routes["/ip/198.51.100.8%2F32"] = { "ip" => "198.51.100.8/32", "type" => "failover", "routedTo" => { "serviceName" => "ns1234.ip-203-0-113.eu" } }
    %w[reverse firewall mitigation].each { |part| routes["/ip/198.51.100.8%2F32/#{part}"] = [] }
    fake_ovh(routes)
    @integration.links.create!(external_id: "vps:vps-abc123.vps.ovh.net", server: servers(:backup))
    @integration.links.create!(external_id: "instance:p1/i-1", server: nil)
    @integration.sync!

    assert_equal [ servers(:web), "service" ], OvhResource.find_by!(name: "198.51.100.8/32").then { [ _1.server, _1.matched_by ] }
    assert_equal [ servers(:backup), "manual" ], OvhResource.find_by!(kind: "vps").then { [ _1.server, _1.matched_by ] }
    assert_nil OvhResource.find_by!(kind: "instance").server
  end

  test "resources gone from OVH are removed" do
    fake_ovh
    @integration.sync!
    routes = ovh_account
    routes["/cloud/project/p1/instance"] = []
    fake_ovh(routes)
    @integration.sync!
    assert_not OvhResource.exists?(kind: "instance")
  end

  test "alerts: each once, never on the first sync, only when enabled" do
    @integration.update!(settings: @integration.settings.merge("alert_unmanaged_service" => true))
    AppSetting.current.update!(dns_alert_outside: true)
    fake_ovh
    @integration.sync!
    assert_equal 0, Activity.where(kind: %w[ovh_service_expiring dns_record_outside_fleet ovh_service_unmanaged]).count

    routes = ovh_account
    routes["/domain/zone/example.com/record?fieldType=A"] = [ 1, 2, 4 ]
    routes["/domain/zone/example.com/record/4"] = { "fieldType" => "A", "subDomain" => "legacy", "target" => "192.0.2.100", "ttl" => 0 }
    fake_ovh(routes)
    2.times { @integration.reload.sync! }
    assert_equal [ "legacy.example.com pointe vers 192.0.2.100, hors du parc" ], Activity.of_kind(:dns_record_outside_fleet).map(&:summary)
    assert_equal 0, Activity.of_kind(:ovh_service_expiring).count, "already expiring at the first sync"
  end

  test "the expiration of the consumer key is read after each sync and announced before it" do
    routes = ovh_account
    routes["/auth/currentCredential"] = routes["/auth/currentCredential"].merge("expiration" => 5.days.from_now.change(usec: 0).iso8601)
    fake_ovh(routes)
    @integration.sync!
    assert_equal 5.days.from_now.to_date, @integration.reload.credential_expires_at.to_date
    assert_equal [ "Clé d'API OVHcloud : expire dans 5 jours (#{I18n.l(5.days.from_now.to_date, format: :long)})" ], Activity.of_kind(:integration_credential_expiring).map(&:summary)

    fake_ovh
    @integration.reload.sync!
    assert_nil @integration.reload.credential_expires_at, "a key without expiration"
  end

  test "deleting the data: resources, DNS records and the memory of the alerts; the next sync is a first one again" do
    AppSetting.current.update!(dns_alert_outside: true)
    fake_ovh
    @integration.sync!
    assert OvhResource.any?
    assert DnsRecord.of_source("ovh").any?
    assert AppSetting.current.reload.dns_alert_state["outside"].key?("ovh")

    @integration.update!(enabled: false)
    assert @integration.purge_data!(user: users(:one))
    assert_empty OvhResource.all
    assert_empty DnsRecord.unscoped.of_source("ovh")
    assert_not AppSetting.current.reload.dns_alert_state["outside"].key?("ovh")

    @integration.update!(enabled: true)
    @integration.sync!
    assert_equal 0, Activity.where(kind: %w[ovh_service_expiring dns_record_outside_fleet ovh_service_unmanaged]).count, "nothing logged for what is already there"
  end

  test "an expiring service is logged when it enters the window" do
    fake_ovh(ovh_account(expiration: 90.days.from_now.to_date))
    @integration.sync!
    fake_ovh(ovh_account(expiration: 20.days.from_now.to_date))
    @integration.reload.sync!
    assert_equal [ "Service OVH « web.example.com » : expire dans 20 jours" ], Activity.of_kind(:ovh_service_expiring).map(&:summary)
  end

  test "health reasons, each alert enabled in the settings" do
    fake_ovh
    @integration.sync!
    reasons = -> { Integrations::Ovh.health_reasons(@integration.reload, servers(:web).reload).map { [ _1.tone, _1.text ] } }
    assert_equal [ [ "warn", "Service OVH « web.example.com » : expire dans 10 j" ] ], reasons.call

    @integration.update!(settings: @integration.settings.merge("expiring_ignore_auto_renew" => true, "alert_firewall_disabled" => true,
                                                                 "alert_reverse_mismatch" => true))
    assert_equal 1, reasons.call.size, "firewall on, reverse = host name, DNS records exist"

    fake_ovh(ovh_account(renew_automatic: true).merge("/ip/203.0.113.10%2F32/firewall/203.0.113.10" => { "enabled" => false },
                                                      "/ip/203.0.113.10%2F32/reverse/203.0.113.10" => { "reverse" => "ns1234.ip-203-0-113.eu." },
                                                      "/domain/zone/example.com/record?fieldType=A" => [ 2 ], "/domain/zone/example.com/record?fieldType=CNAME" => []))
    @integration.sync!
    assert_equal [ [ "warn", "Firewall réseau OVH désactivé sur 203.0.113.10" ], [ "warn", "Reverse DNS de 203.0.113.10 (ns1234.ip-203-0-113.eu) ≠ hostname" ] ], reasons.call
  end

  test "no firewall-disabled reason for an IPv6 block: OVH has no network firewall for IPv6" do
    routes = ovh_account(renew_automatic: true)
    routes["/ip"] += [ "2001:db8:305:2100::1:5a3c/128" ]
    routes["/ip/2001%3Adb8%3A305%3A2100%3A%3A1%3A5a3c%2F128"] = { "ip" => "2001:db8:305:2100::1:5a3c/128", "type" => "dedicated",
                                                                 "routedTo" => { "serviceName" => "ns1234.ip-203-0-113.eu" } }
    routes["/ip/2001%3Adb8%3A305%3A2100%3A%3A1%3A5a3c%2F128/reverse"] = []
    routes["/ip/2001%3Adb8%3A305%3A2100%3A%3A1%3A5a3c%2F128/firewall"] = []
    routes["/ip/2001%3Adb8%3A305%3A2100%3A%3A1%3A5a3c%2F128/mitigation"] = []
    routes["/dedicated/server/ns1234.ip-203-0-113.eu/ips"] += [ "2001:db8:305:2100::1:5a3c/128" ]
    fake_ovh(routes)
    @integration.update!(settings: @integration.settings.merge("alert_firewall_disabled" => true))
    @integration.sync!

    blocks = servers(:web).reload.ovh_resources.select { |resource| resource.kind == "ip" }.map(&:name)
    assert_includes blocks, "2001:db8:305:2100::1:5a3c/128", "the IPv6 block is attached to the server"
    texts = Integrations::Ovh.health_reasons(@integration.reload, servers(:web)).map(&:text)
    assert_not texts.any? { |text| text.include?("Firewall réseau OVH désactivé") }, texts.inspect

    fake_ovh(routes.merge("/ip/203.0.113.10%2F32/firewall/203.0.113.10" => { "enabled" => false }))
    @integration.sync!
    assert_includes Integrations::Ovh.health_reasons(@integration.reload, servers(:web).reload).map(&:text), "Firewall réseau OVH désactivé sur 203.0.113.10",
                    "an IPv4 still warns"
  end

  test "health reason for the ports reachable in IPv6 without the OVH firewall, only when enabled in the settings" do
    extend PortHelpers
    fake_ovh
    @integration.sync!
    record_ports(servers(:web))
    servers(:web).update_columns(extra_addresses: [ "2001:db8::10" ])
    reasons = -> { Integrations::Ovh.health_reasons(@integration.reload, servers(:web).reload).map(&:text) }
    assert_not reasons.call.any? { |text| text.include?("IPv6") }

    AppSetting.current.update!(ovh_ipv6_health: true)
    assert_includes reasons.call, "Ports joignables en IPv6 sans le firewall réseau OVH : 22/tcp, 9100/tcp"

    servers(:web).update_columns(extra_addresses: [])
    assert_not reasons.call.any? { |text| text.include?("IPv6") }, "no public IPv6"
  end

  test "test_connection checks the rights: missing ones, and a key that could write" do
    fake_ovh
    assert_equal "clé valide (validated)", Integrations::Ovh.test_connection(@integration)

    routes = ovh_account
    routes["/auth/currentCredential"] = { "status" => "validated", "rules" => [ { "method" => "GET", "path" => "/ip*" }, { "method" => "DELETE", "path" => "/ip/*" } ] }
    fake_ovh(routes)
    message = Integrations::Ovh.test_connection(@integration)
    assert_match "Droits manquants : GET /auth/currentCredential, GET /domain/zone", message
    assert_match "⚠ Cette clé permet aussi d'écrire (DELETE /ip/*)", message
  end

  test "rights and the prefilled token page follow the chosen products" do
    @integration.update!(settings: @integration.settings.merge("products" => %w[dns vps], "endpoint" => "ovh-ca"))
    assert_equal %w[/auth/currentCredential /domain/zone /domain/zone/* /vps /vps/*], Integrations::Ovh.rights(@integration)
    assert_equal "https://ca.api.ovh.com/createToken/?GET=/auth/currentCredential&GET=/domain/zone&GET=/domain/zone/*&GET=/vps&GET=/vps/*",
                 Integrations::Ovh.token_url(@integration)
  end

  test "one reason per kind of problem, whatever the number of addresses" do
    fake_ovh(ovh_account(renew_automatic: true))
    @integration.sync!
    @integration.update!(settings: @integration.settings.merge("alert_firewall_disabled" => true, "alert_reverse_mismatch" => true))
    OvhResource.of_kind("ip").find_by!(server: servers(:web)).update!(data: {
      "reverse" => { "203.0.113.10" => "a.example.net", "203.0.113.11" => "b.example.net", "203.0.113.12" => nil, "203.0.113.13" => "" },
      "firewall" => %w[203.0.113.10 203.0.113.11].index_with { { "enabled" => false } }
    })
    texts = Integrations::Ovh.health_reasons(@integration.reload, servers(:web).reload).map(&:text)
    assert_equal [ "Firewall réseau OVH désactivé sur 203.0.113.10, 203.0.113.11", "Pas de reverse DNS pour 203.0.113.12, 203.0.113.13",
                   "Reverse DNS différents du hostname : 203.0.113.10, 203.0.113.11" ], texts
  end

  test "an attack filtered by the anti-DDoS: once while it lasts, not a permanent mitigation" do
    path = "/ip/203.0.113.10%2F32/mitigation/203.0.113.10"
    fake_ovh(ovh_account.merge(path => { "permanent" => true, "auto" => true, "state" => "ok" }))
    @integration.sync!
    fake_ovh
    2.times { @integration.reload.sync! }
    assert_equal [ "Attaque sur 203.0.113.10 (Web), filtrée par l'anti-DDoS d'OVH" ], Activity.of_kind(:ovh_mitigation).map(&:summary)

    fake_ovh(ovh_account.merge("/ip/203.0.113.10%2F32/mitigation" => []))
    @integration.reload.sync!
    @integration.update!(settings: @integration.reload.settings.merge("alert_mitigation" => false))
    fake_ovh
    @integration.reload.sync!
    assert_equal 1, Activity.of_kind(:ovh_mitigation).count
  end

  test "the test of the connection names the missing rights in the reader's language" do
    fake_ovh(ovh_account.merge("/auth/currentCredential" => { "status" => "validated", "rules" => [ { "method" => "GET", "path" => "/auth/currentCredential" } ] }))
    assert_match "Missing rights: GET /", I18n.with_locale(:en) { Integrations::Ovh.test_connection(@integration) }
  end
end
