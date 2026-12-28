require "test_helper"

class AssistantCallsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def call!(user, tool, **attributes) = AssistantCall.create!(user: user, token_name: "Laptop", ip: "192.0.2.4", tool: tool, outcome: "ok", duration_ms: 12, answer_bytes: 2048, **attributes)

  test "the administrators see the calls, by user, even those of a deleted one" do
    call!(users(:viewer), "get_server", arguments: { server: "Web" })
    call!(users(:operator), "find", arguments: { text: "443" }, outcome: "refused")
    call!(nil, "list_notes")
    sign_in users(:one)

    get settings_assistant_calls_path
    assert_response :success
    assert_select "tr.assistant-call", 3
    assert_select "tr.assistant-call", /#{users(:viewer).email}.*Laptop.*192\.0\.2\.4.*get_server.*server: Web/m
    assert_select ".call-outcome", 1
    assert_select ".settings-nav a[aria-current=page][href=?]", settings_assistant_path

    get settings_assistant_calls_path(user: users(:operator).id)
    assert_select "tr.assistant-call", 1
  end

  test "the others do not" do
    sign_in users(:operator)
    get settings_assistant_calls_path
    assert_response :forbidden
  end
end
