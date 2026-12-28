require "test_helper"

class AccessTokensControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def create_params(**attributes) = { access_token: { name: "Laptop", lifetime: 30, current_password: "password1234", **attributes } }

  test "signed out: nothing is created" do
    assert_no_difference -> { AccessToken.count } do
      post access_tokens_path, params: create_params
    end
    assert_redirected_to new_user_session_path
  end

  test "a viewer creates a token, shown once and logged without it" do
    sign_in users(:viewer)
    post access_tokens_path, params: create_params(user_id: users(:one).id)

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    token = users(:viewer).access_tokens.sole
    plain = css_select("input.access-token").first["value"]
    assert_equal token, AccessToken.authenticate(plain)
    assert_in_delta 30.days.from_now, token.expires_at, 5

    activity = Activity.of_kind(:access_token_created).sole
    assert_includes activity.summary, "« Laptop »"
    assert_not_includes activity.data.to_json, plain

    get account_path
    assert_select "#access-tokens .access-token-row", text: /Laptop.*#{plain.last(4)}/m
    assert_not_includes response.body, plain
  end

  test "a wrong password or an invalid lifetime creates nothing and says why" do
    sign_in users(:viewer)
    [ { current_password: "wrong" }, { current_password: "" }, { lifetime: 9999 } ].each do |attributes|
      assert_no_difference -> { AccessToken.count } do
        post access_tokens_path, params: create_params(**attributes)
      end
      assert_response :unprocessable_entity
      assert_select "#access-tokens details[open] form.add-access-token"
    end
  end

  test "a user revokes their token, not another user's" do
    mine = AccessToken.create!(user: users(:viewer), name: "Mine")
    other = AccessToken.create!(user: users(:one), name: "Other")
    sign_in users(:viewer)

    delete access_token_path(mine)
    assert_redirected_to account_path(anchor: "access-tokens")
    delete access_token_path(other)
    assert_response :not_found
    assert_equal [ other ], AccessToken.all.to_a
    assert_equal "Jeton d'accès « Mine » de viewer@example.com révoqué", Activity.of_kind(:access_token_revoked).sole.summary
  end

  test "an administrator sees and revokes the tokens of everyone, nobody else does" do
    token = AccessToken.create!(user: users(:viewer), name: "Laptop")

    sign_in users(:operator)
    delete settings_access_token_path(token)
    assert_response :forbidden

    sign_in users(:one)
    get settings_users_path
    assert_select "#access-tokens .access-token-row", text: /Laptop.*viewer@example.com/m
    delete settings_access_token_path(token)
    assert_redirected_to settings_users_path(anchor: "access-tokens")
    assert_not AccessToken.exists?(token.id)
  end
end
