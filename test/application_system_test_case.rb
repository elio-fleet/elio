require "test_helper"
require "capybara/selenium/driver"

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeReset)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Chrome's password manager and leak detection pop up (invisibly in headless
  # mode) after a form with "password1234" is submitted and swallow the next
  # clicks: turn them off.
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    # The tests read the interface in French (see config/environments/test.rb).
    options.add_preference("intl.accept_languages", "fr-FR,fr")
    options.add_argument("--lang=fr-FR")
    options.add_preference("credentials_enable_service", false)
    options.add_preference("profile.password_manager_enabled", false)
    options.add_preference("profile.password_manager_leak_detection", false)
    options.add_argument("--disable-features=PasswordLeakDetection,PasswordManagerOnboarding,PasswordCheck")
    # Browser console, read by the tests (Content Security Policy violations).
    options.add_option("goog:loggingPrefs", { browser: "ALL" })
  end

  include TcpHelpers

  # Pages load several Turbo Frames in parallel: give elements a bit more time.
  Capybara.default_max_wait_time = 5

  # Server pages check the port and SSH access on display: point every server
  # at a closed local port so no test reaches the network (or waits for it).
  setup { Server.update_all(host: "127.0.0.1", port: closed_port) }

  # Start without the cookies of the previous test: a request of that test
  # still running when Capybara reset the session (after its teardown) may
  # have set its session cookie again (seen on GitHub: "already signed in").
  setup { Capybara.reset_session! }

  # Let the frames still loading finish, so their requests cannot run into the
  # next test (and slow it down) once this one is over.
  teardown { page.has_no_selector?("turbo-frame[busy]", wait: 10) }

  # A server's page checks its SSH access on display, and the failure (always,
  # in these tests) moves the rest of the page down: a click made at that
  # moment lands beside its target. To call before the first click, and again
  # after a change of tab, which loads the page again.
  def wait_for_ssh_check
    page.document.assert_selector "turbo-frame[complete]:not([busy])", text: "Diagnostiquer"
  end

  # The fleet page's actions are in its "Actions" menu.
  def fleet_action(label)
    find("#fleet-actions summary").click
    within("#fleet-actions [role=menu]") { click_on label }
  end

  # The app replaces confirm() with its own dialog (app/javascript/confirm_dialog.js).
  # Looked up from the document root, whatever the current `within` scope.
  # The buttons are pressed by a DOM click, not at mouse coordinates: on a
  # slow machine the dialog may still be moving into place, and a click on
  # its backdrop cancels.
  # type: the name to type first, for a deletion that asks for it.
  def accept_app_confirm(button = nil, type: nil)
    yield
    dialog = page.document.find("#confirm-dialog[open]")
    if type
      assert dialog.find("[data-confirm-accept]", visible: :all).disabled?, "the name must be typed first"
      dialog.find("#confirm-dialog-name").set(type)
    end
    (button ? dialog.find_button(button) : dialog.find("[data-confirm-accept]")).execute_script("this.click()")
    page.document.assert_no_selector "#confirm-dialog[open]"
  end

  # Closes the flash toasts: one paused under the mouse (toast#pause on
  # mouseenter) never goes away and can cover the actions menu next to it.
  def dismiss_toasts
    all(".toast button[data-action='toast#dismiss']").each(&:click)
    assert_no_selector ".toast"
  end

  def dismiss_app_confirm
    yield
    page.document.find("#confirm-dialog[open]").find_button("Annuler").execute_script("this.click()")
    page.document.assert_no_selector "#confirm-dialog[open]"
  end
end
