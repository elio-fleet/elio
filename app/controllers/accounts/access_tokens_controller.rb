# The access tokens of the signed-in user, in My account. Creating one asks
# for the password (a session left open must not give a lasting access) and
# shows the token, once.
class AccessTokensController < ApplicationController
  throttle only: :create, to: 10, within: 10.minutes, redirect: :account_path, by: -> { current_user.id }

  def create
    attributes = params.expect(access_token: %i[name lifetime current_password])
    @new_token = AccessToken.new(attributes.slice(:name, :lifetime).merge(user: current_user))
    unless current_user.valid_password?(attributes[:current_password])
      @new_token.errors.add(:base, :wrong_password)
      return render "accounts/show", status: :unprocessable_entity
    end
    return render "accounts/show", status: :unprocessable_entity unless @new_token.save

    Activity.record!(:access_token_created, name: @new_token.name, email: current_user.email, expires_on: @new_token.expires_at.to_date.iso8601)
    response.headers["Cache-Control"] = "no-store"
    render :created
  end

  def destroy
    token = current_user.access_tokens.find(params[:id])
    token.revoke!
    redirect_to account_path(anchor: "access-tokens"), notice: t("access_tokens_controller.revoked", name: token.name), status: :see_other
  end
end
