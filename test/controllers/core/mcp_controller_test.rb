require "test_helper"

class McpControllerTest < ActionDispatch::IntegrationTest
  include StubHelpers

  setup do
    Throttled::STORE.clear
    AppSetting.current.update!(assistant_enabled: true)
    @token = AccessToken.create!(user: users(:viewer), name: "Laptop")
  end
  teardown { Throttled::STORE.clear }

  def mcp(method, params = {}, token: @token.plain_token, version: "2025-11-25", **headers)
    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json, headers: {
      "Authorization" => ("Bearer #{token}" if token), "Content-Type" => "application/json",
      "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => version, **headers
    }.compact
  end

  # The same in the protocol without a handshake (2026-07-28).
  def modern(method, params = {})
    meta = { "io.modelcontextprotocol/protocolVersion" => "2026-07-28", "io.modelcontextprotocol/clientCapabilities" => {},
             "io.modelcontextprotocol/clientInfo" => { name: "test", version: "1" } }
    mcp(method, params.merge(_meta: meta), version: "2026-07-28", "Mcp-Method" => method, **({ "Mcp-Name" => params[:name] } if params[:name]).to_h)
  end

  test "off: nothing is there, even with a valid token" do
    AppSetting.current.update!(assistant_enabled: false)
    mcp("tools/list")
    assert_response :not_found
    assert_empty response.body
  end

  test "without a valid token: 401, whatever the session" do
    [ nil, "elio_wrong" ].each do |token|
      mcp("tools/list", token: token)
      assert_response :unauthorized
      assert_match(/Bearer/, response.headers["WWW-Authenticate"])
      assert_equal "Elio refused this access token: missing, expired or revoked.", response.body
    end
    users(:viewer).deactivate!
    mcp("tools/list")
    assert_response :unauthorized
  end

  test "a client connects with the handshake, without a session or a cookie" do
    mcp("initialize", { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "test", version: "1" } })

    assert_response :success
    result = response.parsed_body["result"]
    assert_equal [ "elio", Elio::VERSION, "2025-11-25" ], [ result.dig("serverInfo", "name"), result.dig("serverInfo", "version"), result["protocolVersion"] ]
    assert_match(/read-only/, result["instructions"])
    assert_nil response.headers["Set-Cookie"]
    assert_nil response.headers["Mcp-Session-Id"]
    assert_equal "no-store", response.headers["Cache-Control"]

    mcp("tools/list")
    assert_kind_of Array, response.parsed_body.dig("result", "tools")
    assert_equal "127.0.0.1", @token.reload.last_used_ip
  end

  test "a tool answers, with the categories of the settings" do
    AppSetting.current.update!(assistant_categories: [])
    mcp("tools/call", { name: "get_server", arguments: { server: "Web" } })
    answer = JSON.parse(response.parsed_body.dig("result", "content", 0, "text"))
    assert_equal [ "Web", nil, "http://www.example.com/servers/#{servers(:web).id}" ], answer.values_at("name", "network", "url")

    modern("tools/call", { name: "list_servers", arguments: { stat: "ok" } })
    assert response.parsed_body.dig("result", "isError"), "an unknown parameter is refused"
  end

  test "a client connects without the handshake" do
    modern("server/discover")
    assert_response :success
    assert_includes response.parsed_body.dig("result", "supportedVersions"), "2026-07-28"

    modern("tools/list")
    assert_response :success
    assert_equal "private", response.parsed_body.dig("result", "cacheScope")
  end

  test "no long stream is opened" do
    get mcp_path, headers: { "Authorization" => "Bearer #{@token.plain_token}", "Accept" => "text/event-stream" }
    assert_response :method_not_allowed
    modern("subscriptions/listen", { notifications: { toolsListChanged: true } })
    assert_response :not_found
  end

  test "a page of another site and a request too big are refused" do
    mcp("tools/list", "Origin" => "https://evil.example")
    assert_response :forbidden
    mcp("tools/list", { cursor: "x" * Assistant::Endpoint::MAX_REQUEST_BYTES })
    assert_response :content_too_large
  end

  test "an error inside a tool gives no detail to the client and is logged" do
    failing = MCP::Tool.define(name: "failing", description: "x", input_schema: { type: "object", properties: {} }) { raise "secret detail" }
    log = StringIO.new
    stub_method_until_teardown(Assistant::Endpoint, :tools, [ failing ])
    stub_method_until_teardown(Rails, :logger, ActiveSupport::Logger.new(log))
    mcp("tools/call", { name: "failing", arguments: {} })

    assert_no_match(/secret detail/, response.body)
    assert_match(/error/i, response.body)
    assert_match(/secret detail/, log.string)
    assert_no_match(/#{@token.plain_token}/, log.string)
  end

  test "wrong tokens are limited per address, requests per token" do
    20.times { mcp("tools/list", token: "elio_wrong") }
    mcp("tools/list", token: "elio_wrong")
    assert_response :too_many_requests
    mcp("tools/list")
    assert_response :success, "a valid token is not blocked by the wrong ones of the same address"

    119.times { mcp("ping") }
    mcp("ping")
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
    assert_match(/wait a minute/, response.body)
  end

  test "each tool called is written down, refusals and faults included, without secrets" do
    mcp("tools/list")
    assert_empty AssistantCall.all, "listing the tools reads nothing"

    mcp("tools/call", { name: "list_servers", arguments: { search: "password=hunter2" } })
    mcp("tools/call", { name: "get_server", arguments: { server: "Nowhere" } })
    calls = AssistantCall.recent.to_a.reverse
    assert_equal [ %w[list_servers ok], %w[get_server refused] ], calls.map { |call| [ call.tool, call.outcome ] }
    assert_equal [ users(:viewer), "Laptop", "127.0.0.1", { "search" => "password=[hidden]" } ], calls.first.values_at(:user, :token_name, :ip, :arguments)
    assert_operator calls.first.answer_bytes, :>, 10

    stub_method_until_teardown(FleetSummary, :new, ->(*, **) { raise "boom" })
    mcp("tools/call", { name: "fleet_overview", arguments: {} })
    assert_equal "error", AssistantCall.recent.first.outcome
    assert_not_includes response.body, "boom"
  end
end
