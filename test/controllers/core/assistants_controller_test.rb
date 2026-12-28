require "test_helper"

class AssistantsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup { sign_in users(:one) }

  test "off at first, every category ticked, no way to connect shown" do
    get settings_assistant_path

    assert_select "input[type=checkbox][name=?][checked]", "app_setting[assistant_enabled]", 0
    assert_select "#assistant-categories input[type=checkbox][checked]", Assistant::CATEGORIES.size
    assert_select "#assistant-connect", 0
    assert_select ".assistant-provider"
    assert_select ".assistant-http"
  end

  test "over HTTPS, no warning about the tokens" do
    https!
    get settings_assistant_path
    assert_select ".assistant-http", 0
  end

  test "an administrator turns it on with some categories; it is logged" do
    patch settings_assistant_path, params: { app_setting: { assistant_enabled: "1", assistant_categories: %w[journal docker unknown] } }

    assert_redirected_to settings_assistant_path
    assert_equal [ true, %w[docker journal] ], AppSetting.current.then { |setting| [ setting.assistant_enabled?, setting.assistant_categories ] }
    assert_equal "Les assistants IA peuvent lire Elio : Docker et Journal", Activity.of_kind(:assistant_access_changed).sole.summary

    get settings_assistant_path
    assert_select "#assistant-connect .mcp-address", text: "http://www.example.com/mcp"

    patch settings_assistant_path, params: { app_setting: { assistant_enabled: "1", assistant_categories: %w[docker journal] } }
    assert_equal 1, Activity.of_kind(:assistant_access_changed).count, "nothing changed"

    patch settings_assistant_path, params: { app_setting: { assistant_enabled: "0" } }
    assert_equal [ false, [] ], AppSetting.current.then { |setting| [ setting.assistant_enabled?, setting.assistant_categories ] }
    assert_equal "Les assistants IA ne peuvent plus lire Elio", Activity.recent.first.summary
  end

  test "My account says when nothing accepts the tokens, and how to connect once it does" do
    get account_path
    assert_select "#access-tokens .assistant-off"

    AppSetting.current.update!(assistant_enabled: true)
    get account_path
    assert_select "#access-tokens .assistant-off", 0
    post access_tokens_path, params: { access_token: { name: "Laptop", lifetime: 30, current_password: "password1234" } }
    plain = css_select("input.access-token").first["value"]
    assert_equal %(claude mcp add --transport http elio http://www.example.com/mcp --header "Authorization: Bearer #{plain}"), css_select("input.mcp-command").first["value"]
  end
end
