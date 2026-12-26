require "test_helper"

class FieldErrorsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup { sign_in users(:one) }

  test "a refused field says why below it, tied to the field for screen readers; the others say nothing" do
    post servers_path, params: { server: { name: "x", host: "", port: 22, username: "root" } }
    assert_response :unprocessable_entity
    assert_select "input#server_host[aria-invalid=true][aria-describedby='server_host-error']"
    assert_select "p#server_host-error.field-error", text: /Doit être rempli/
    assert_select "#server_name-error, .field_with_errors", 0
  end

  test "the settings of an extension and of a score provider too" do
    patch settings_integration_path("uptime_kuma"), params: { integration: { enabled: "1", values: { url: "ftp://x", api_key: "k" } } }
    assert_select ".integration-field[data-field=url] .field-error"
    assert_select ".integration-field[data-field=api_key] .field-error", 0

    post settings_score_providers_path, params: { score_provider: { name: "X", url_template: "http://x.test", format: "json", json_path: "a" } }
    assert_select "#url_template-error"
    assert_select "#json_path-error", 0
  end
end
