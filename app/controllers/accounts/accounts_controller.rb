# "My account": password, two-factor authentication and preferences of the signed-in user.
class AccountsController < ApplicationController
  include Throttled

  skip_before_action :require_two_factor_setup, :redirect_to_password_change
  require_permission :operate, only: :default_key_account

  throttle only: :password, to: 10, within: 10.minutes, redirect: :account_path, by: -> { current_user.id }

  def show
  end

  def password
    if current_user.update_with_password(params.expect(user: %i[current_password password password_confirmation]))
      bypass_sign_in(current_user)
      redirect_to account_path, notice: t("flash.accounts.password_changed")
    else
      render :show, status: :unprocessable_entity
    end
  end

  # The interface language of the user (blank: the browser's).
  def locale
    current_user.update!(locale: params.expect(user: [ :locale ])[:locale])
    I18n.with_locale(request_locale) do # the new choice
      redirect_to account_path(anchor: "language"), notice: t(".saved")
    end
  rescue ActiveRecord::RecordInvalid
    redirect_to account_path(anchor: "language"), alert: t(".invalid")
  end

  # The account "Add my key temporarily" picks first (blank: Elio's login account).
  def default_key_account
    current_user.default_key_account = params.expect(user: [ :default_key_account ])[:default_key_account]
    if current_user.save
      redirect_to account_path(anchor: "my-keys"), notice: t(".saved"), status: :see_other
    else
      redirect_to account_path(anchor: "my-keys"), alert: t(".invalid"), status: :see_other
    end
  end
end
