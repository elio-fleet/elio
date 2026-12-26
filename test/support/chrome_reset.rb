# Capybara clears the browser between two tests with the origin "*", which
# Chrome refuses since version 158 ("* is not a valid URL"). Same clearing,
# without the wildcard: every cookie, and the local storage of the test server
# (the only origin the tests visit). To drop once Capybara no longer sends "*".
module ChromeReset
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Storage.clearCookies")
    origin = Capybara.current_session.server_url
    super(cmd, params.merge(origin:)) if origin
  end
end
