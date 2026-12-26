require "test_helper"

class DnsAlertsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup { Integration.create!(kind: "technitium", enabled: true, settings: { "url" => "https://d.test" }, secrets: { "api_token" => "t" }) }

  test "the DNS section appears with a DNS source, and saves the common alerts" do
    sign_in users(:one)
    get settings_integrations_path
    assert_select "#dns-alerts form[action=?]", settings_dns_alerts_path do
      assert_select "input[type=checkbox][name='dns_alerts[outside]']"
      assert_select "input[type=checkbox][name='dns_alerts[without_name]']"
      assert_select "input[type=checkbox][name='dns_alerts[conflict]']"
      assert_select "input[name='dns_alerts[ignored_group_ids][]'][value=?]", server_groups(:staging).id.to_s
    end

    patch settings_dns_alerts_path, params: { dns_alerts: { outside: "1", without_name: "1", conflict: "0", ignored_group_ids: [ "", server_groups(:staging).id.to_s, "999999" ] } }
    assert_redirected_to settings_integrations_path(anchor: "dns-alerts")
    settings = AppSetting.current.reload
    assert_equal [ true, true, false, [ server_groups(:staging).id ] ],
                 [ settings.dns_alert_outside, settings.dns_alert_without_name, settings.dns_alert_conflict, settings.dns_without_name_ignored_group_ids ]
  end

  test "the known addresses and the CNAME alert are saved, an invalid address is refused, each alert says what it would report" do
    sign_in users(:one)
    patch settings_dns_alerts_path, params: { dns_alerts: { outside: "1", dangling: "1", known_addresses: "203.0.113.7, 198.51.100.0/24\n2001:db8::/32" } }
    settings = AppSetting.current.reload
    assert_equal [ true, %w[203.0.113.7 198.51.100.0/24 2001:db8::/32] ], [ settings.dns_alert_dangling, settings.dns_known_addresses ]

    patch settings_dns_alerts_path, params: { dns_alerts: { outside: "0", known_addresses: "cdn.example.com" } }
    assert_equal "Une adresse connue n'est pas une IP ou une plage valide.", flash[:alert]
    assert AppSetting.current.reload.dns_alert_outside, "nothing saved"

    get settings_integrations_path
    assert_select "textarea[name='dns_alerts[known_addresses]']", text: /198\.51\.100\.0\/24/
    assert_select ".dns-alert-count[data-alert=without_name]", "· 3 actuellement"
  end

  test "no DNS section without a DNS source; administrators only" do
    Integration.find_by!(kind: "technitium").update!(enabled: false)
    sign_in users(:one)
    get settings_integrations_path
    assert_select "#dns-alerts", 0

    sign_in users(:operator)
    patch settings_dns_alerts_path, params: { dns_alerts: { outside: "1" } }
    assert_response :forbidden
  end
end
