require "test_helper"

class SshKeysControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActionMailer::TestHelper
  include TwoFactorHelpers

  test "requires authentication" do
    assert_no_changes -> { SshKey.current.public_key } do
      post ssh_key_path
    end
    assert_redirected_to new_user_session_path
  end

  test "generates the first key" do
    SshKey.delete_all
    sign_in users(:one)

    assert_difference "SshKey.count", 1 do
      post ssh_key_path
    end

    assert_redirected_to settings_path
    assert_equal "Clé SSH générée. Ajoutez la clé publique sur vos serveurs.", flash[:notice]
  end

  test "regenerates and replaces the existing key" do
    sign_in users(:one)
    old_public_key = ssh_keys(:main).public_key

    assert_no_difference "SshKey.count" do
      post ssh_key_path, params: { password: "password1234" }
    end

    assert_not_equal old_public_key, SshKey.current.public_key
    assert_redirected_to settings_path
    assert_equal "Nouvelle clé SSH générée. Remplacez l'ancienne clé publique sur vos serveurs.", flash[:notice]
  end

  test "its page tells the rotation from the regeneration and asks for the password" do
    sign_in users(:one)
    get new_ssh_key_path

    assert_select "#regenerate-key form[action=?] button", settings_key_rotations_path, text: "Faire tourner la clé"
    assert_select "#regenerate-key", text: /3 serveurs sont coupés jusqu'à leur réparation/
    assert_select "#regenerate-key input[type=password][name=password]"

    SshKey.delete_all
    get new_ssh_key_path
    assert_redirected_to settings_path
  end

  test "nothing changes without the right password, or the code of an admin with two-factor" do
    sign_in users(:one)
    assert_no_changes -> { SshKey.current.public_key } do
      post ssh_key_path
      assert_response :unprocessable_entity
      assert_select "#error_explanation", text: "Mot de passe incorrect : rien n'a été modifié."

      enable_two_factor(users(:one))
      post ssh_key_path, params: { password: "password1234", code: "000000" }
      assert_response :unprocessable_entity
      assert_select "#regenerate-key input[name=code]"
    end
    assert_changes -> { SshKey.current.public_key } do
      post ssh_key_path, params: { code: next_totp(users(:one)) }
    end
  end

  test "every admin is told by email" do
    sign_in users(:one)
    assert_enqueued_emails(User.active.admin.count) { post ssh_key_path, params: { password: "password1234" } }

    SshKey.delete_all
    assert_no_enqueued_emails { post ssh_key_path } # the first key is no news
  end

  test "the settings list the servers to repair until each accepts the new key" do
    ssh_keys(:main).update_columns(created_at: 2.days.ago)
    Server.update_all(created_at: 1.day.ago, ssh_ok: true, ssh_checked_at: 1.hour.ago)
    sign_in users(:one)
    get settings_path
    assert_select "#key-reinstallation", 0

    post ssh_key_path, params: { password: "password1234" }
    servers(:web).update_columns(ssh_ok: true, ssh_checked_at: 1.minute.from_now)
    get settings_path
    assert_select "#key-reinstallation h3", text: "Serveurs où la nouvelle clé fonctionne : 1 sur 3"
    assert_select "#key-reinstallation form[action=?] input[name='server_ids[]']", server_inventories_path, 2
  end

  test "logs the generation with its author" do
    sign_in users(:one)

    post ssh_key_path, params: { password: "password1234" }

    activity = Activity.of_kind(:ssh_key_generated).sole
    assert_equal users(:one), activity.user
    assert_equal "Clé Elio régénérée", activity.summary
  end
end
