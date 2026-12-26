require "test_helper"

class Settings::DockerRegistriesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include StubHelpers
  include HttpsServerHelpers

  setup { sign_in users(:one) }

  def add(host, user = "elio", token = "ghp_secret") = post(settings_docker_registry_path, params: { registry: { host: host, user: user, token: token } })
  def accounts = ImageRegistry::Credentials.all

  test "an account per registry, kept encrypted, never shown back, replaced then deleted" do
    AppSetting.current.update!(docker_registry_credentials: "index.docker.io alice old\n\nregistry.test:5000 bob t0ken")
    add "https://GHCR.io/"
    assert_equal "Compte enregistré pour ghcr.io.", flash[:notice]
    add "docker.io", "alice", "new"
    assert_equal({ "docker.io" => %w[alice new], "registry.test:5000" => %w[bob t0ken], "ghcr.io" => %w[elio ghp_secret] }, accounts)
    assert_not_includes AppSetting.connection.select_value("SELECT docker_registry_credentials FROM app_settings"), "ghp_secret"

    get settings_docker_path
    assert_select "li.docker-registry", 3
    assert_select "li.docker-registry[data-registry='ghcr.io']", text: /elio/
    assert_no_match "ghp_secret", response.body

    delete settings_docker_registry_path(registry: "ghcr.io")
    assert_equal %w[docker.io registry.test:5000], accounts.keys
    delete settings_docker_registry_path(registry: "ghcr.io")
    assert_response :not_found
  end

  test "a wrong registry, user or token is refused" do
    [ [ "ghcr.io/acme" ], [ "http://x.test" ], [ "" ], [ "ghcr.io", "a b" ], [ "ghcr.io", "elio", "" ], [ "ghcr.io", "elio", "x\ny z w" ] ].each do |arguments|
      add(*arguments)
      assert_match "Compte refusé", flash[:alert], arguments.inspect
    end
    assert_empty accounts
  end

  test "an account is tested with its registry: accepted, refused, not asked" do
    open_registry = false
    handler = lambda do |_method, path, headers|
      if open_registry || headers["authorization"] == "Bearer good" then http_response("200 OK", "{}")
      elsif path.start_with?("/token") && headers["authorization"] == "Basic #{Base64.strict_encode64("elio:right")}" then http_response("200 OK", { token: "good" }.to_json)
      elsif path.start_with?("/token") then http_response("401 Unauthorized")
      else http_response("401 Unauthorized", "", "Www-Authenticate" => %(Bearer realm="https://#{headers["host"]}/token",service="registry.test"))
      end
    end
    with_https_server(ImageRegistry::Client, handler: handler) do |host, requests|
      test_account = lambda do
        follow_redirect! # the message of the account just saved
        post test_settings_docker_registry_path(registry: host)
        flash[:notice] || flash[:alert]
      end
      add host, "elio", "right"
      assert_equal "#{host} accepte le compte.", test_account.()
      follow_redirect!
      assert_equal [ "/v2/", "/token?service=registry.test", "/v2/" ], Array.new(3) { requests.pop[1] }
      add host, "elio", "wrong"
      assert_equal "#{host} n'a pas accepté le compte : Jeton du registre refusé (HTTP 401)", test_account.()
      open_registry = true
      follow_redirect!
      add host
      assert_equal "#{host} répond sans demander de compte : rien à vérifier.", test_account.()
    end
  end
end
