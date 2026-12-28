require "test_helper"

class AccessTokenTest < ActiveSupport::TestCase
  def create_token(user: users(:viewer), **attributes) = AccessToken.create!(user: user, name: "Laptop", **attributes)

  test "the token is given once and only its digest is kept" do
    token = create_token

    assert_match(/\Aelio_[1-9A-HJ-NP-Za-km-z]{40}\z/, token.plain_token)
    assert_nil AccessToken.find(token.id).plain_token
    assert_not_includes AccessToken.connection.select_rows("SELECT * FROM access_tokens").flatten.map(&:to_s), token.plain_token
    assert_equal "elio_…#{token.plain_token.last(4)}", token.hint
    assert_equal token, AccessToken.authenticate(token.plain_token)
  end

  test "a wrong, empty or expired token is refused" do
    token = create_token(lifetime: 30)

    [ nil, "", "elio_", token.digest, "#{token.plain_token}x", token.plain_token.delete_prefix("elio_") ].each do |text|
      assert_nil AccessToken.authenticate(text), text.inspect
    end
    travel 30.days - 1.minute
    assert AccessToken.authenticate(token.plain_token)
    travel 2.minutes
    assert_nil AccessToken.authenticate(token.plain_token)
  end

  test "only the proposed lifetimes, a name, and a bounded number per user" do
    assert_not AccessToken.new(user: users(:viewer), name: "x", lifetime: 3650).valid?
    assert_not AccessToken.new(user: users(:viewer), name: " ").valid?

    AccessToken::MAX_PER_USER.times { create_token }
    extra = AccessToken.new(user: users(:viewer), name: "x")
    assert_not extra.valid?
    assert extra.errors.of_kind?(:base, :too_many)
  end

  test "a deactivated account loses its tokens, also once reactivated" do
    token = create_token
    users(:viewer).deactivate!

    assert_nil AccessToken.authenticate(token.plain_token)
    users(:viewer).reactivate!
    assert_nil AccessToken.authenticate(token.plain_token)
  end

  test "refused while a new password is asked, revoked by the new password" do
    token = create_token
    users(:viewer).require_password_change!
    assert_nil AccessToken.authenticate(token.plain_token)

    users(:viewer).update!(password: "another-password-1", password_confirmation: "another-password-1")
    assert_equal 0, users(:viewer).access_tokens.count
  end

  test "refused while a mandatory second factor is not set up" do
    token = create_token(user: users(:operator))
    AppSetting.current.update!(require_operator_two_factor: true)
    assert_nil AccessToken.authenticate(token.plain_token)
  end

  test "the last use is written at most once a minute per address" do
    freeze_time
    token = create_token
    token.used!(ip: "192.0.2.1")
    first = token.last_used_at

    travel 30.seconds
    token.used!(ip: "192.0.2.1")
    assert_equal first, token.reload.last_used_at
    token.used!(ip: "192.0.2.2")
    assert_equal [ Time.current, "192.0.2.2" ], [ token.reload.last_used_at, token.last_used_ip ]
  end
end
