require "application_system_test_case"

class SettingsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in users(:one)
  end

  test "generating the first SSH key from the settings page" do
    SshKey.delete_all
    visit root_path
    assert_selector "#onboarding-ssh_key:not(.is-done)"

    find("nav a[title='Paramètres']").click
    click_on "Générer une clé SSH"

    assert_text "Clé SSH générée."
    assert_field "ssh-public-key", with: SshKey.current.public_key
  end

  test "regenerating asks for the password on its own page" do
    visit settings_path
    old_key = SshKey.current.public_key

    find("#ssh-key-actions summary").click
    click_on "Régénérer la clé"
    fill_in "Votre mot de passe", with: "wrong"
    click_on "Supprimer l'ancienne clé et en générer une nouvelle"
    assert_text "Mot de passe incorrect"

    fill_in "Votre mot de passe", with: "password1234"
    click_on "Supprimer l'ancienne clé et en générer une nouvelle"
    assert_text "Nouvelle clé SSH générée."
    assert_no_field "ssh-public-key", with: old_key
  end

  test "copy button confirms the copy" do
    visit settings_path
    page.driver.browser.add_permission("clipboard-write", "granted")

    within("[data-controller=clipboard]", match: :first) do
      click_on "Copier"
      assert_text "Copié"
    end
  end

  test "choosing a dedicated account and Elio's address updates the command to copy" do
    visit settings_path

    within "#ssh-key-install" do
      select "Compte dédié, sans sudo", from: "Compte utilisé par Elio"
      fill_in "Nom du compte", with: "monitor"
      fill_in "Limiter à l'adresse d'Elio (facultatif)", with: "203.0.113.10"
      click_on "Appliquer"

      assert_field "ssh-install-command", with: /useradd -m -s \/bin\/bash monitor.*from="203\.0\.113\.10" ssh-ed25519/
      assert_text "Ajoutez ensuite le serveur avec le compte monitor."
    end
    assert_selector "#ssh-key-presence", text: "Clés pas encore scannées sur 3 serveurs"
  end
end
