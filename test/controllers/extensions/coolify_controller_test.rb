require "test_helper"

class CoolifyControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include StubHelpers
  include CoolifyHelpers
  include PortHelpers

  setup do
    sign_in users(:viewer)
    fake_coolify
    servers(:web).update!(extra_addresses_text: "203.0.113.21")
    @integration = enable_coolify("tok-tools", "tok-maps")
    @integration.sync!
  end

  test "404 while the extension is off" do
    @integration.update!(enabled: false)
    get coolify_path
    assert_response :not_found
  end

  test "every resource of every team, what needs attention first, with its server" do
    get coolify_path
    assert_response :success
    assert_select "h1", "Coolify"
    names = css_select("#coolify-resources tr.coolify-resource td:first-child span.font-medium").map(&:text)
    assert_equal "n8n", names.first, "the stopped service first"
    assert_equal %w[api-facturation atlas back-office n8n pg-facturation tiles].sort, names.sort
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001]" do
      assert_select ".server-chip", "Web"
      assert_select ".coolify-state[data-state=healthy]"
      assert_select "a[href='https://api.example.com']"
    end
    assert_select "tr.coolify-resource[data-uuid=appatlas00000000000000001]", text: /hors du parc/
    assert_select "#stat-coolify-attention", text: /1/
    assert_select "#stat-coolify-unattached", text: /2/
  end

  test "filters and search" do
    get coolify_path(filter: "attention")
    assert_equal [ "n8n" ], css_select("tr.coolify-resource td:first-child span.font-medium").map(&:text)
    get coolify_path(filter: "databases")
    assert_equal %w[n8n pg-facturation], css_select("tr.coolify-resource td:first-child span.font-medium").map(&:text), "with the service holding a database"
    assert_select "tr.coolify-resource[data-uuid=svcn8n0000000000000000003]", text: /Service · PostgreSQL/
    get coolify_path(q: "admin.example")
    assert_equal [ "back-office" ], css_select("tr.coolify-resource td:first-child span.font-medium").map(&:text)
    get coolify_path(q: "nothing-like-it")
    assert_select ".empty-state", text: /Aucune ressource/
  end

  test "filters by project, environment and state, kept by the other filters" do
    get coolify_path
    assert_select "select#coolify-project option", text: "Outils"
    assert_select "select#coolify-environment option", text: "staging"

    get coolify_path(project: "Facturation")
    names = css_select("tr.coolify-resource td:first-child span.font-medium").map(&:text)
    assert_includes names, "api-facturation"
    assert_not_includes names, "atlas"
    assert_select "a.filter-chip[data-filter=applications][href*='project=Facturation']"

    get coolify_path(environment: "staging")
    assert css_select("tr.coolify-resource").any?
    assert css_select("tr.coolify-resource td:nth-child(3)").all? { |cell| cell.text.include?("staging") }

    get coolify_path(state: "stopped")
    assert_equal [ "n8n" ], css_select("tr.coolify-resource td:first-child span.font-medium").map(&:text)
    get coolify_path(state: "healthy")
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001]"
    assert_select "tr.coolify-resource[data-uuid=svcn8n0000000000000000003]", 0

    get coolify_path(project: "Unknown", state: "nope")
    assert_equal 6, css_select("tr.coolify-resource").size, "an unknown value is ignored"
    get coolify_path(project: "Atlas", state: "stopped")
    assert_select ".empty-state", text: /Aucune ressource/
  end

  test "a domain watched by an Uptime Kuma probe shows the probe and its state" do
    UptimeKumaMonitor.create!(monitor_id: "9", name: "API", monitor_type: "http", url: "https://api.example.com/up", status: 0)
    get coolify_path
    assert_select ".coolify-monitor", 0, "Uptime Kuma off: nothing shown"

    Integration.create!(kind: "uptime_kuma").update_column(:enabled, true)
    get coolify_path
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001] a.coolify-monitor[data-state=down][title='Sonde Uptime Kuma API : hors ligne'][href=?]",
                  monitors_path(q: "API")
    assert_select "tr.coolify-resource[data-uuid=appback000000000000000002] .coolify-monitor", 0
    get server_path(servers(:web), tab: "coolify")
    assert_select "#coolify-resources tr.coolify-resource[data-uuid=appapi000000000000000001] a.coolify-monitor[data-state=down]"
  end

  test "servers running Coolify's proxy that no connection attaches are listed, with a way to connect their team" do
    get coolify_path
    assert_select "#coolify-unconnected", 0

    servers(:db).inventory_snapshots.create!(category: "docker", status: "ok", data: { "docker" => "ok", "containers" => [ { "name" => "coolify-proxy" } ] },
                                             collected_at: Time.current, checked_at: Time.current)
    get coolify_path
    assert_select "#coolify-unconnected" do
      assert_select ".server-chip", servers(:db).name
      assert_select ".attention-item", text: /aucune connexion ne le rattache/
      assert_select "a.attention-action", 0, "a viewer cannot add a connection"
    end

    sign_in users(:one)
    get coolify_path
    assert_select "#coolify-unconnected a.attention-action[href=?]", new_settings_integration_connection_path("coolify")
  end

  test "a failed connection is said in the subtitle" do
    @integration.connections.last.update!(last_error: "refusé")
    get coolify_path
    assert_select "header", text: /Connexion en échec : Cartographie/
  end

  test "the Coolify tab of a managed server, absent elsewhere" do
    get server_path(servers(:web), tab: "coolify")
    assert_select ".server-tabs a", text: /Coolify\s*4/
    assert_select "#server-coolify .coolify-server" do
      assert_select "[data-status=team]", text: /Outils internes/
      assert_select "[data-status=reachable]", text: /joignable/
    end
    assert_select "#coolify-resources tr.coolify-resource", 4
    assert_select "tr.coolify-resource[data-uuid=appback000000000000000002]" do
      assert_select "td", text: "Facturation / production"
      assert_select ".coolify-state[data-state=running]"
    end
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001] td.font-mono", "main @ 623a4be"
    assert_select "tr.coolify-resource[data-uuid=appback000000000000000002] td.font-mono", "main"
    assert_select "#coolify-resources", text: /pas de health check/
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001] .coolify-domain[data-dns]", 0, "no DNS source: not checked"
    assert_select "tr.coolify-resource[data-uuid=appapi000000000000000001] a[href=?]",
                  "https://coolify.example.com/project/projbilling00000000000001/environment/envprod0000000000000001/application/appapi000000000000000001", text: "api-facturation"
    assert_select "tr.coolify-resource[data-uuid=appback000000000000000002] .deploy-failed", "échec"
    assert_equal %w[failed finished failed], css_select("#coolify-deployments li.coolify-deployment").map { |item| item["data-status"] }
    assert_select "#coolify-deployments li.coolify-deployment", text: /chore: 0.5.15.*webhook git/m
    assert_select "#coolify-deployments a.coolify-deployment-logs[href=?]",
                  "https://coolify.example.com/project/projbilling00000000000001/environment/envprod0000000000000001/application/appapi000000000000000001/deployment/dep0000000000000000000002"
    assert_select "#coolify-backups li.coolify-backup[data-uuid=dbpg000000000000000000004][data-state=late]" do
      assert_select ".backup-state", "en retard"
      assert_equal %w[success failed success], css_select(".backup-execution").map { |square| square["data-status"] }
    end
    assert_select "#coolify-backups li.coolify-service-database[data-name=postgresql]", text: /n8n › postgresql.*base du service · PostgreSQL.*sauvegardes non lisibles/m

    get server_path(servers(:backup))
    assert_select ".server-tabs a", text: /Coolify/, count: 0
  end

  test "the Docker tab names the containers after their Coolify resource" do
    containers = [ { "name" => "appapi000000000000000001-20261108T120000", "state" => "running" },
                   { "name" => "postgresql-svcn8n0000000000000000003", "state" => "exited" },
                   { "name" => "web-appback000000000000000002-0451", "project" => "appback000000000000000002", "service" => "web", "state" => "running" },
                   { "name" => "coolify-proxy", "state" => "running" } ]
    servers(:web).inventory_snapshots.create!(category: "docker", status: "ok", data: { "docker" => "ok", "containers" => containers, "images" => [] },
                                              collected_at: Time.current, checked_at: Time.current)
    get server_path(servers(:web), tab: "docker")
    assert_select "tr.docker-container-row[data-name=appapi000000000000000001-20261108T120000] .coolify-container", "api-facturation"
    assert_select "tr.docker-container-row[data-name=postgresql-svcn8n0000000000000000003] .coolify-container", "n8n › postgresql"
    assert_select "tr.docker-container-row[data-name=web-appback000000000000000002-0451] .coolify-container", "back-office › web"
    assert_select "tr.docker-container-row[data-name=coolify-proxy] .coolify-container", 0
  end

  test "the Firewall tab and the Ports page name the Coolify resource that publishes a port" do
    record_ports(servers(:web))
    record_containers(servers(:web), [ { "name" => "n8n-svcn8n0000000000000000003", "state" => "running", "ports" => "0.0.0.0:9100->5678/tcp" } ])
    get server_path(servers(:web), tab: "firewall")
    assert_select ".coolify-port-owner[title=n8n-svcn8n0000000000000000003]", "n8n"
    get ports_path
    assert_select ".coolify-port-owner", "n8n"
  end

  test "the project of the servers in the fleet list, not while the extension is off" do
    get servers_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(servers(:web))} a.coolify-projects", text: /Facturation/
    @integration.update!(enabled: false)
    get servers_path
    assert_select "a.coolify-projects", 0
  end

  test "image vulnerabilities and deployments name the resource, on its tab and in Docker" do
    api = CoolifyResource.find_by!(name: "api-facturation")
    name = "#{api.uuid}-092157000000"
    deployed = Time.zone.parse(api.deployments.first["at"])
    servers(:web).inventory_snapshots.create!(category: "docker", status: "ok", collected_at: Time.current, checked_at: Time.current, data: { "docker" => "ok",
      "containers" => [ { "name" => name, "image" => "registry.test/api:1", "state" => "running", "created_at" => (deployed + 1.minute).iso8601, "restarts" => 0 } ],
      "images" => [ { "id" => "sha256:abc", "reference" => "registry.test/api:1", "tags" => [ "registry.test/api:1" ], "used" => true, "size" => 1 } ], "scans" => {} })
    servers(:web).server_vulnerabilities.create!(cve: "CVE-2026-0001", source: "scanner", origin: "image", image: "registry.test/api:1", source_package: "openssl", packages: [ "libssl3" ],
                                                 installed_version: "1", fixed_version: "2", severity: "high")

    get server_path(servers(:web), tab: "coolify")
    assert_select "tr.coolify-resource[data-uuid=#{api.uuid}] .coolify-image-cves", text: /1 CVE dans l'image, 1 corrigeable/
    assert_select ".coolify-deployment .deployment-container", 1
    get server_path(servers(:web), tab: "docker")
    assert_select ".container-deployment", text: /623a4be/
    get server_path(servers(:web), tab: "docker", section: "images")
    assert_select ".image-resources", text: /api-facturation/
    get docker_path(tab: "cves")
    assert_select ".image-uses", text: /\(api-facturation\)/
  end

  test "a container created by hand has no deployment" do
    api = CoolifyResource.find_by!(name: "api-facturation")
    assert_nil api.deployment_of("created_at" => (Time.zone.parse(api.deployments.first["finished_at"]) + 1.day).iso8601)
    assert_nil api.deployment_of("created_at" => nil)
  end

  test "probes: the resource behind a probe, and the domains without one" do
    Integration.find_or_initialize_by(kind: "uptime_kuma").update!(enabled: true, settings: { "url" => "https://uptime.example.test" }, secrets: { "api_key" => "k" })
    UptimeKumaMonitor.create!(monitor_id: 1, name: "API", monitor_type: "http", url: "https://api.example.com/up", status: 1, server: servers(:web))

    get monitors_path
    assert_select ".monitor-resource", text: /api-facturation/
    assert_select "#suggested-monitors .suggested-monitor[data-domain='admin.example.com']", text: /back-office/
    assert_select ".suggested-monitor[data-domain='api.example.com']", 0
    assert_select "#suggested-monitors a[href='https://uptime.example.test/add']"
    get server_path(servers(:web), tab: "monitors")
    assert_select ".suggested-monitor[data-domain='admin.example.com']"
  end
end
