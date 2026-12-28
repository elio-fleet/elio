require "test_helper"

class Assistant::ContextToolsTest < ActiveSupport::TestCase
  include AssistantHelpers
  include UptimeKumaHelpers
  include OvhHelpers
  include GandiHelpers
  include CoolifyHelpers

  setup do
    @web, @db = servers(:web), servers(:db)
  end

  test "every kind of event is classified" do
    assert_equal Activity::KINDS.keys.map(&:to_s).sort, (Assistant::Events::JOURNAL + Assistant::Events::KINDS.values.flatten).sort
    assert_empty Assistant::Events::KINDS.keys - Assistant::CATEGORIES
  end

  test "the journal is searched by text, day, severity and server, in English" do
    Activity.record!(:service_failed, server: @web, user: nil, service: "nginx.service")
    Activity.record!(:server_unreachable, server: @db, user: nil)
    Activity.record!(:server_back_online, server: @db, user: nil).update_columns(created_at: 3.days.ago)

    events = I18n.with_locale(:fr) { ask("search_journal") }["events"]
    assert_equal [ "Database", "Web", "Database" ], events.map { |event| event["server"] }
    assert_match(/nginx\.service/, events.second["details"])
    assert_match %r{\Ahttps://elio\.example/journal/\d+\z}, events.first["url"]
    assert_equal 1, ask("search_journal", search: "nginx")["total"]
    assert_equal 2, ask("search_journal", server: "Database")["total"]
    assert_equal 1, ask("search_journal", to: 2.days.ago.to_date.iso8601)["total"]
    assert_equal 2, ask("search_journal", severity: "warning")["total"]
  end

  test "the journal does not tell what the closed categories hide, not even to a search" do
    Activity.record!(:service_failed, server: @web, user: nil, service: "nginx.service")
    Activity.record!(:server_note_added, server: @web, user: nil, excerpt: "call Bob")
    Activity.record!(:health_warning, server: @web, user: nil, reasons: [ reason("health.container_unhealthy", name: "shop-front") ])

    closed = ask("search_journal", categories: %w[journal])
    assert_equal [ true ], closed["events"].map { |event| event["details_not_shared"] }
    [ "nginx", "Bob", "shop-front" ].each { |hidden| assert_not_includes closed.to_json, hidden }
    assert_equal 0, ask("search_journal", categories: %w[journal], search: "shop-front")["total"]
    assert_equal 1, ask("search_journal", search: "shop-front")["total"]
  end

  test "the notes are given as written, the pinned ones first, without the secrets and the addresses not shared" do
    @web.notes.create!(user: users(:one), body: "Old **disk**, password: hunter2")
    @db.notes.create!(user: users(:one), body: "Replica of 203.0.113.9", pinned_at: Time.current)

    notes = ask("list_notes")["notes"]
    assert_equal [ [ "Database", true ], [ "Web", nil ] ], notes.map { |note| note.values_at("server", "pinned") }
    assert_equal "Old **disk**, password: [hidden]", notes.last["text"]
    assert_equal 1, ask("list_notes", search: "disk")["total"]
    assert_equal 0, ask("list_notes", search: "hunter2")["total"]
    assert_equal 0, ask("list_notes", search: "203.0.113", categories: %w[notes])["total"]
    closed = ask("list_notes", categories: %w[notes]).to_json
    [ "203.0.113.9", users(:one).email ].each { |hidden| assert_not_includes closed, hidden }
    assert_equal users(:one).email, notes.last["author"]
  end

  test "the probes, the DNS, the hosting and Coolify are told with the server they lead to" do
    enable_uptime_kuma
    enable_ovh
    gandi = enable_gandi
    gandi.update!(state: { "domains" => [ { "fqdn" => "example.com", "expires_at" => 10.days.from_now.iso8601, "autorenew" => false } ] })
    connection = enable_coolify.connections.sole
    UptimeKumaMonitor.create!(monitor_id: "1", name: "Shop", url: "https://shop.example.com/", status: 0, server: @web)
    UptimeKumaMonitor.create!(monitor_id: "2", name: "Mail", status: 1)
    DnsRecord.create!(source: "ovh", source_id: "1", zone: "example.com", name: "shop.example.com", record_type: "A", value: "203.0.113.7", server: @web)
    OvhResource.create!(kind: "vps", external_id: "vps-1", name: "vps-1", server: @web, expires_at: 200.days.from_now.to_date, data: { "offer" => "VPS Value" }, addresses: [ "203.0.113.7" ])
    CoolifyResource.create!(connection: connection, kind: "application", uuid: "a1", name: "api", status: "exited", server: @web, data: { "domains" => [ "api.example.com" ] })
    CoolifyResource.create!(connection: connection, kind: "service", uuid: "s1", name: "wiki", status: "running:healthy", server: @web)

    assert_equal [ [ "Shop", "Web" ] ], ask("list_monitors", state: "down")["monitors"].map { |monitor| monitor.values_at("name", "server") }
    assert_equal [ "shop.example.com" ], ask("list_dns_records", search: "203.0.113.7")["records"].map { |record| record["name"] }
    assert_equal %w[list_dns_records list_monitors list_applications].index_with { |tool| tool == "list_applications" ? 2 : 1 },
                 %w[list_dns_records list_monitors list_applications].index_with { |tool| ask(tool, search: "web")["total"] }, "a search finds the name of the server too"
    assert_equal 0, ask("list_dns_records", problem: "outside_fleet")["total"]
    assert_equal %w[example.com vps-1], ask("list_hosting")["services"].map { |service| service["name"] }
    assert_equal [ "example.com" ], ask("list_hosting", expires_within_days: 30)["services"].map { |service| service["name"] }
    assert_equal %w[api wiki], ask("list_applications")["applications"].map { |application| application["name"] }
    assert_equal [ "api" ], ask("list_applications", problems_only: true)["applications"].map { |application| application["name"] }

    closed = %w[list_monitors list_hosting list_applications].map { |tool| ask(tool, categories: %w[extensions]).to_json }.join
    [ "203.0.113.7", "shop.example.com", "api.example.com" ].each { |hidden| assert_not_includes closed, hidden }
  end
end
