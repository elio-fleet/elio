require "application_system_test_case"

class SignInTest < ApplicationSystemTestCase
  include TwoFactorHelpers

  test "signing in through the form opens a session" do
    visit new_user_session_path
    fill_in "Email", with: "viewer@example.com"
    fill_in "Mot de passe", with: "password1234"
    click_on "Se connecter"

    assert_selector "h1", text: "Vue d'ensemble"
    within("nav.main-nav") { click_on "Serveurs" }
    assert_selector "h1", text: "Serveurs"
    assert_selector ".sidebar .user-role", text: "Lecture"
  end

  # As the extension of a password manager does: the values, then synthetic events.
  def fill_like_a_manager(values)
    execute_script(<<~JS, values)
      for (const [name, value] of Object.entries(arguments[0])) {
        const field = document.querySelector(`input[name="${name}"]`)
        field.dispatchEvent(new KeyboardEvent("keydown", { key: "a", bubbles: true }))
        field.value = value
        for (const type of ["input", "change"]) field.dispatchEvent(new Event(type, { bubbles: true }))
      }
    JS
  end

  test "the fields filled by a password manager sign in without a click, code included" do
    enable_two_factor(users(:operator))
    visit new_user_session_path
    fill_like_a_manager("user[email]" => "operator@example.com", "user[password]" => "password1234")

    assert_selector "h2", text: "Double authentification"
    fill_like_a_manager("code" => next_totp(users(:operator)))
    assert_text "Connexion réussie."
    assert_selector ".sidebar .user-role", text: "Opérateur"
  end

  test "a refused password or code is not sent again by itself" do
    enable_two_factor(users(:operator))
    visit new_user_session_path
    fill_like_a_manager("user[email]" => "operator@example.com", "user[password]" => "wrong-password")
    assert_selector "form[data-filled-submit-enabled-value=false]"
    fill_like_a_manager("user[email]" => "operator@example.com", "user[password]" => "password1234")
    sleep 0.6
    assert_selector "h2", text: "Connexion"
    assert_equal 1, users(:operator).reload.failed_attempts

    click_on "Se connecter"
    assert_selector "h2", text: "Double authentification"
    fill_like_a_manager("code" => "000000")
    assert_selector "#error_explanation"
    fill_like_a_manager("code" => "000000")
    sleep 0.6
    assert_equal 2, users(:operator).reload.failed_attempts
  end

  test "what is typed by hand waits for the button" do
    enable_two_factor(users(:operator))
    visit new_user_session_path
    fill_in "Email", with: "operator@example.com"
    fill_in "Mot de passe", with: "password1234"
    sleep 0.6
    click_on "Se connecter"

    assert_selector "h2", text: "Double authentification"
    fill_in "Code", with: next_totp(users(:operator))
    sleep 0.6
    click_on "Vérifier"
    assert_text "Connexion réussie."
  end

  # Some managers fill the page as soon as it opens.
  test "signing out does not sign in again by itself" do
    visit new_user_session_path
    fill_like_a_manager("user[email]" => "viewer@example.com", "user[password]" => "password1234")
    assert_selector "h1", text: "Vue d'ensemble"
    click_on "Déconnexion"
    assert_selector "h2", text: "Connexion"
    fill_like_a_manager("user[email]" => "viewer@example.com", "user[password]" => "password1234")
    sleep 0.6
    assert_selector "h2", text: "Connexion"
  end
end
