# /mcp: where an AI assistant reads Elio (Model Context Protocol, see
# Assistant::Endpoint), with an access token of a user and nothing else: no
# session, no cookie. Apart from ApplicationController, whose redirections and
# browser checks are for pages; AccessToken.authenticate applies the same
# conditions to the account. 404 while the access is off.
class McpController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  wrap_parameters false

  before_action -> { head :not_found }, unless: -> { Assistant.enabled? }
  # Wrong tokens, per IP; then the requests of each token.
  rate_limit to: 20, within: 1.minute, store: Throttled::STORE, name: "mcp_refused", unless: -> { access_token }, with: -> { too_many_requests }
  before_action :require_token
  rate_limit to: 120, within: 1.minute, store: Throttled::STORE, name: "mcp", by: -> { access_token.id }, with: -> { too_many_requests }

  def handle
    access_token.used!(ip: request.remote_ip)
    call_log = Assistant::CallLog.new(token: access_token, ip: request.remote_ip)
    status, headers, body = Assistant::Endpoint.new(call_log: call_log, locale: user_locale).call(request)
    headers.each { |name, value| response.headers[name] = value }
    response.headers["Cache-Control"] = "no-store"
    self.status = status
    self.response_body = body
  end

  private

  def access_token
    return @access_token if defined?(@access_token)

    @access_token = authenticate_with_http_token { |token, _options| AccessToken.authenticate(token) }
  end

  def user_locale = Elio::Locales.find(access_token.user.locale) || Elio::Locales.find(AppSetting.current.default_locale) || I18n.default_locale

  def require_token
    return if access_token

    response.headers["WWW-Authenticate"] = 'Bearer realm="Elio"'
    render plain: "Elio refused this access token: missing, expired or revoked.", status: :unauthorized
  end

  # The clients show the text to the model, which then knows it only has to wait.
  def too_many_requests
    response.headers["Retry-After"] = "60"
    render plain: "Too many requests to Elio: wait a minute, then try again.", status: :too_many_requests
  end
end
