require "application_system_test_case"

# On a desktop screen (1,400 px), the tables of these pages fit their card:
# "Run now" and the read-only role were cut, behind a horizontal scrollbar.
class WideTablesTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include StubHelpers
  include UptimeKumaHelpers

  setup do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 1400, height: 900, deviceScaleFactor: 1, mobile: false)
    sign_in users(:one)
  end

  teardown { page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }

  test "the automations, with their last run" do
    Automation.all_kinds.each { |automation| automation.update!(last_run_at: 7.minutes.ago, last_result: "7/7 servers inventoried") }
    assert_fits "#automations", on: settings_automations_path
  end

  test "what each role can do" do
    assert_fits ".permissions-matrix", on: settings_users_path
  end

  test "the probes, one of them attached to no server" do
    enable_uptime_kuma
    uptime_kuma_metrics(metrics_page(
      { id: 1, name: "Old VPN gateway", hostname: "192.0.2.44", status: 1, uptime: 0.9998 },
      { id: 2, name: "shop.example.com", type: "http", url: "https://shop.example.com/a/long/path/to/check", hostname: "null", status: 1, cert_days: 23, uptime: 0.9995 }
    ))
    Integration.find_by!(kind: "uptime_kuma").sync!
    UptimeKumaMonitor.find_by!(monitor_id: "2").update!(server: servers(:web), matched_by: "manual", response_time_ms: 1234.5)
    assert_fits "#monitors", on: monitors_path
    assert_selector "#monitors .monitor-unmatched"
  end

  private

  # In both languages: the French texts are longer.
  def assert_fits(table, on:)
    %w[en fr].each do |locale|
      users(:one).update!(locale: locale)
      visit on
      assert_selector "html[lang=#{locale}] #{table} td"
      overflow = evaluate_script("(() => { const table = document.querySelector(#{table.to_json}); return table.scrollWidth - table.parentElement.clientWidth })()")
      assert_operator overflow, :<=, 0, "#{table} is cut by #{overflow} px (#{locale})"
    end
  end
end
