require "application_system_test_case"

# From the settings to an answer: the whole path of an AI assistant.
class AccessTokensSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  test "an administrator opens the access, creates a token, and the command shown works until the token is revoked" do
    sign_in users(:one)
    visit settings_assistant_path
    check I18n.t("settings.assistants.show.enable")
    click_button I18n.t("words.save")
    assert_selector "#assistant-connect .mcp-command"

    visit account_path(anchor: "access-tokens")
    find(".add-access-token-box summary").click
    within ".add-access-token" do
      fill_in "access_token[name]", with: "Laptop"
      fill_in "access_token[current_password]", with: "password1234"
      click_button I18n.t("accounts.access_tokens.submit")
    end
    command = find(".mcp-command").value
    token = command[/Bearer (elio_\w+)/, 1]
    address = command[%r{http://\S+/mcp}]

    assert_equal "200", ask_overview(address, token).code
    assert_includes ask_overview(address, token).body, servers(:db).name

    visit account_path(anchor: "access-tokens")
    assert_no_text token
    within(".access-token-row") { click_button I18n.t("access_tokens.token.revoke") }
    within("dialog[open]") { click_button I18n.t("access_tokens.token.revoke") }
    assert_selector ".access-tokens-empty"
    assert_equal "401", ask_overview(address, token).code
  end

  private

  def ask_overview(address, token)
    Net::HTTP.post(URI(address), { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "fleet_overview", arguments: {} } }.to_json,
                   "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", "Authorization" => "Bearer #{token}", "MCP-Protocol-Version" => "2025-11-25")
  end
end
