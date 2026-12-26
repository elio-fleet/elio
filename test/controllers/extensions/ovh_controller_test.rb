require "test_helper"

class OvhControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActionView::RecordIdentifier
  include StubHelpers
  include OvhHelpers
  include PortHelpers

  setup do
    sign_in users(:one)
    servers(:web).update_columns(ip_addresses: [ "203.0.113.10" ])
    servers(:web).inventory_snapshots.create!(category: "os", status: "ok", data: { "hostname" => "web.example.com" }, collected_at: Time.current, checked_at: Time.current)
    @integration = enable_ovh
    fake_ovh
    @integration.sync!
  end

  test "404 while disabled, and no trace" do
    @integration.update!(enabled: false)
    get ovh_path
    assert_response :not_found

    sign_in users(:one)
    get server_path(servers(:web))
    assert_select "#server-hosting", 0
    assert_select "nav.main-nav a", text: "Hébergement", count: 0
  end

  test "the services tab, for every role" do
    sign_in users(:viewer)
    get ovh_path

    assert_select "nav.main-nav a[data-integration-link][aria-current=page]", "Hébergement"
    assert_select "#stat-ovh-services .stat-value", "3"
    assert_select "#stat-ovh-unattached .stat-value", "1"
    assert_select "#stat-ovh-expiring .stat-value", "1"
    assert_select "a#stat-ovh-dns[href=?] .stat-value", dns_records_path(source: "ovh"), text: "3"
    assert_select "tr.ovh-resource", 3
    assert_select "tr.ovh-resource[data-kind=dedicated] .ovh-server a[href=?]", server_path(servers(:web), anchor: "server-hosting"), text: "Web"
    assert_select "tr.ovh-resource[data-kind=dedicated] .ovh-expiration", text: /\d{4}/
    assert_select "form.ovh-link-form", 0
  end

  test "IP tab, filters; the DNS records are on the DNS page of the fleet" do
    get ovh_path(tab: "ips")
    assert_select "tr.ovh-resource[data-kind=ip]", 2

    get ovh_path(tab: "dns")
    assert_redirected_to dns_records_path(source: "ovh")
    get dns_records_path(source: "ovh", filter: "outside")
    assert_select "tr.dns-record[data-source=ovh]", 1
    assert_select "tr.dns-record", text: /old\.example\.com.*hors du parc/m

    get ovh_path(tab: "services", q: "staging")
    assert_select "tr.ovh-resource", 1
  end

  test "the hosting card of the overview: service and IP with reverse; the former OVH tab redirects to it" do
    record_ports(servers(:web))
    get server_path(servers(:web), tab: "ovh")
    assert_redirected_to server_path(servers(:web), anchor: "server-hosting")

    get server_path(servers(:web))
    assert_select "nav.server-tabs a[data-tab=ovh]", 0
    assert_select "#server-hosting .ovh-service", text: /Advance-1.*Serveur dédié.*gra3/m
    assert_select "#server-hosting .ovh-ip[data-block='203.0.113.10/32'] .ovh-reverse", "web.example.com"

    get server_path(servers(:web), tab: "dns")
    assert_select "#server-dns tr.dns-record[data-source=ovh]", 2
  end

  test "the Firewall tab: the ports listening in IPv6 are not covered by the OVH firewall" do
    record_ports(servers(:web))
    get server_path(servers(:web), tab: "firewall")
    assert_select "#server-firewall-ports th", text: "IPv6", count: 0
    assert_select ".ipv6-warning", 0

    servers(:web).update_columns(extra_addresses: [ "2001:db8::10" ])
    get server_path(servers(:web), tab: "firewall")
    assert_select "#server-firewall-ports th", text: "IPv6"
    assert_select "tr.firewall-port[data-port='22/tcp'] .ipv6-not-covered", "Non couvert (IPv6)"
    assert_select "tr.firewall-port[data-port='9100/tcp'] .ipv6-not-covered"
    assert_select "tr.firewall-port[data-port='6432/tcp'] .ipv6-not-covered", 0
    assert_select ".ipv6-warning", text: /22\/tcp, 9100\/tcp, sur 2001:db8::10/
    assert_select ".server-prompt[data-kind=firewall] textarea", text: /IPv6 publique 2001:db8::10 : non couverte par le firewall réseau OVH/
  end

  test "attach a service by hand, back to automatic through a sync" do
    vps = OvhResource.find_by!(kind: "vps")
    post ovh_resource_link_path(vps), params: { server_id: servers(:backup).id }
    assert_equal [ servers(:backup), "manual" ], vps.reload.then { [ _1.server, _1.matched_by ] }

    @integration.reload.sync!
    assert_equal servers(:backup), vps.reload.server

    delete ovh_resource_link_path(vps)
    assert_empty @integration.links.reload
    assert_redirected_to task_path(BackgroundTask.recent.first)
  end

  test "attaching is for operators" do
    sign_in users(:viewer)
    post ovh_resource_link_path(OvhResource.first), params: { server_id: servers(:db).id }
    assert_response :forbidden
  end

  test "the settings page explains the rights of the API key, with the prefilled token page" do
    get edit_settings_integration_path("ovh")
    assert_select ".ovh-rights-button", text: /Droits à donner à la clé API/
    assert_select "dialog.ovh-rights .ovh-rights-list", text: %r{GET /ip/\*}
    assert_select "dialog.ovh-rights a.ovh-token-link[href^='https://eu.api.ovh.com/createToken/?GET=/auth/currentCredential']"
    assert_select "input[type=checkbox][name='integration[values][products][]']", 7
    assert_select "input[type=password][name='integration[values][application_secret]']:not([value])"
    assert_not_includes response.body, "app-secret"
  end

  test "the Firewall tab: OVH network firewall rules, their effect on each public port, anti-DDoS, and the prompt" do
    record_ports(servers(:web))
    get server_path(servers(:web), tab: "firewall")

    assert_select "#server-ovh-firewall .ovh-firewall-rule", 3
    assert_select "#server-ovh-firewall .ovh-firewall-rule", text: "0 autoriser tcp eq 22 depuis 192.0.2.0/24"
    assert_select "#server-ovh-firewall .ovh-mitigation", text: /automatique/
    assert_select "#server-firewall-ports th", text: "OVH 203.0.113.10"
    assert_select "tr.firewall-port[data-port='22/tcp'] .ovh-port .ovh-firewall-verdict", "OVH : sources limitées"
    assert_select "tr.firewall-port[data-port='9100/tcp'] .ovh-port .ovh-firewall-verdict", "OVH : bloqué"
    assert_select "#server-firewall .server-prompt[data-kind=firewall]" do
      assert_select "button.server-prompt-button", /Prompt pour proposer des règles de firewall/
      assert_select "dialog textarea.server-prompt-text", /hébergé chez OVHcloud.*203\.0\.113\.10.*n°\d+ (permit|deny)/m
    end
  end

  test "services outside the fleet come first, stand out, and can be added to it" do
    get ovh_path
    row = css_select("tr.ovh-resource").first
    assert_match "Staging", row.text
    assert_select row, ".ovh-outside"
    link = css_select("tr.ovh-resource a.ovh-add").first
    assert_equal new_server_path(name: "Staging", address: "198.51.100.20"), link["href"]
    get link["href"]
    assert_select "input[name='server[name]'][value=Staging]"
    assert_select "input[name='server[host]'][value='198.51.100.20']"

    sign_in users(:viewer)
    get ovh_path
    assert_select "a.ovh-add, a.ovh-manager, #ovh-link-batch, input[name='resource_ids[]']", 0
  end

  test "links to the OVHcloud control panel, of the endpoint of the account" do
    get ovh_path
    assert_select "tr[data-kind=dedicated] a.ovh-manager[href=?]", "https://manager.eu.ovhcloud.com/#/dedicated/server/ns1234.ip-203-0-113.eu"
    assert_select "tr[data-kind=instance] a.ovh-manager[href=?]", "https://manager.eu.ovhcloud.com/#/public-cloud/pci/projects/p1/instances" if OvhResource.of_kind("instance").first.data["project"] == "p1"

    @integration.update!(settings: @integration.settings.merge("endpoint" => "ovh-ca"))
    get server_path(servers(:web))
    assert_select "#server-hosting a.ovh-manager[href^=?]", "https://manager.ca.ovhcloud.com/#/"
  end

  test "attaches several resources at once, kept by the next synchronization, or detaches them" do
    ids = OvhResource.services.pluck(:id)
    post ovh_link_batch_path, params: { resource_ids: ids, server_id: servers(:db).id }
    assert_redirected_to ovh_path
    assert_equal [ servers(:db) ], OvhResource.services.map(&:server).uniq
    @integration.reload.sync!
    assert_equal [ [ servers(:db).id, "manual" ] ], OvhResource.services.pluck(:server_id, :matched_by).uniq

    post ovh_link_batch_path, params: { resource_ids: OvhResource.services.pluck(:id), server_id: "none" }
    assert_equal [ nil ], OvhResource.services.pluck(:server_id).uniq

    post ovh_link_batch_path, params: { server_id: "none" }
    assert_equal "Cochez au moins une ressource et choisissez un serveur.", flash[:alert]
  end

  test "settings: the steps while no key is saved, then the rights the key really has" do
    get edit_settings_integration_path("ovh")
    assert_select ".ovh-granted summary", text: /lecture seule/
    assert_select ".ovh-right-missing", 0

    @integration.update_columns(state: @integration.state.merge("rights" => [ { "method" => "GET", "path" => "/ip/*" }, { "method" => "POST", "path" => "/vps/*" } ]))
    get edit_settings_integration_path("ovh")
    assert_select ".ovh-right-missing", text: /GET \/vps/
    assert_select ".ovh-granted li", text: /POST \/vps\/\* — peut écrire/

    @integration.update_columns(secrets: {}, enabled: false)
    get edit_settings_integration_path("ovh")
    assert_select "section.integration-help .ovh-key-steps li", 3
    assert_select "dialog .ovh-key-steps", 0
  end
end
