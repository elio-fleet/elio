require "test_helper"

class AccountMailerTest < ActionMailer::TestCase
  include TwoFactorHelpers

  test "a backup code used: when, from where, how many are left" do
    enable_two_factor(users(:operator))

    mail = AccountMailer.backup_code_used(users(:operator), ip: "203.0.113.7", at: Time.zone.local(2026, 11, 14, 9, 30))

    assert_equal [ "operator@example.com" ], mail.to
    assert_equal "Un code de secours a servi à vous connecter à Elio", mail.subject
    body = mail.body.to_s
    assert_match "votre compte Elio operator@example.com le samedi 14 novembre 2026 09h30 (adresse IP : 203.0.113.7)", body
    assert_match "Il vous reste 10 codes de secours.", body
    assert_match "http://example.com/account", body
  end

  test "in the language of the user, and says when no code is left" do
    users(:operator).update!(locale: "en", otp_backup_codes: [])

    mail = AccountMailer.backup_code_used(users(:operator), ip: "203.0.113.7", at: Time.current)

    assert_equal "A backup code was used to sign in to Elio", mail.subject
    assert_match "You have no backup code left", mail.body.to_s
  end

  test "the confirmation of a new email goes to the new address, with a link valid one day" do
    user = users(:operator)
    user.request_email_change("new@example.com", current_password: "password1234", confirm: true)

    mail = AccountMailer.email_change_confirmation(user)

    assert_equal [ "new@example.com" ], mail.to
    assert_equal "Confirmez votre nouvel email pour Elio", mail.subject
    body = mail.body.to_s
    assert_match "Le compte Elio operator@example.com a demandé à utiliser désormais cette adresse (new@example.com)", body
    assert_match "Le lien est valable 24 heures", body
    token = body[%r{/account/email/confirm\?token=(\S+)}, 1]
    assert_equal user, User.find_by_token_for(:email_change, CGI.unescape(token))
  end

  test "the current address is told about the change, in the language of the user" do
    user = users(:operator)
    user.update!(locale: "en")
    user.request_email_change("new@example.com", current_password: "password1234", confirm: true)

    mail = AccountMailer.email_change_requested(user)

    assert_equal [ "operator@example.com" ], mail.to
    assert_equal "Your Elio email is about to change", mail.subject
    assert_match "your Elio account operator@example.com to new@example.com was asked", mail.body.to_s
    assert_match "http://example.com/account", mail.body.to_s
  end

  test "a sign in from a new browser: when, from where, which browser" do
    mail = AccountMailer.new_device_sign_in(users(:operator), ip: "203.0.113.7", at: Time.zone.local(2026, 11, 14, 9, 30), browser: "Mozilla/5.0 (X11; Linux x86_64) Firefox/140.0")

    assert_equal [ "operator@example.com" ], mail.to
    assert_equal "Nouvelle connexion à Elio depuis un autre navigateur", mail.subject
    body = mail.body.to_s
    assert_match "votre compte Elio operator@example.com a eu lieu depuis un nouveau navigateur le samedi 14 novembre 2026 09h30 (adresse IP : 203.0.113.7)", body
    assert_match "Navigateur : Mozilla/5.0 (X11; Linux x86_64) Firefox/140.0", body
    assert_match "http://example.com/account", body
  end

  test "a sign in from a new browser, in English and without a user agent" do
    users(:operator).update!(locale: "en")

    mail = AccountMailer.new_device_sign_in(users(:operator), ip: "203.0.113.7", at: Time.current, browser: "")

    assert_equal "New sign in to Elio from another browser", mail.subject
    assert_no_match "Browser:", mail.body.to_s
  end

  test "a password changed: when, and what to do if it was not them" do
    mail = AccountMailer.password_changed(users(:operator), at: Time.zone.local(2026, 11, 14, 9, 30))

    assert_equal [ "operator@example.com" ], mail.to
    assert_equal "Votre mot de passe Elio a été changé", mail.subject
    body = mail.body.to_s
    assert_match "votre compte Elio operator@example.com a été changé le samedi 14 novembre 2026 09h30", body
    assert_match "prévenez tout de suite un administrateur", body
    assert_match "http://example.com/account", body
  end

  test "Elio's key regenerated: who, from where, what is cut" do
    mail = AccountMailer.elio_key_regenerated(users(:one), by: "bob@example.com", ip: "203.0.113.7", at: Time.zone.local(2026, 11, 14, 9, 30))

    assert_equal "La clé SSH d'Elio a été régénérée", mail.subject
    assert_match "bob@example.com a régénéré la clé SSH d'Elio le samedi 14 novembre 2026 09h30 (adresse IP : 203.0.113.7)", mail.body.to_s
    assert_match "à 3 serveurs", mail.body.to_s
    assert_match "http://example.com/settings", mail.body.to_s
  end
end
