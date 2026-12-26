# Enabling / disabling 2FA and regenerating backup codes for the signed-in user.
# The secret being set up stays in the session until a code confirms it.
class TwoFactorSettingsController < ApplicationController
  include Throttled

  skip_before_action :require_two_factor_setup, only: %i[new create]

  # A session left open must not allow guessing the code.
  throttle only: %i[destroy backup_codes], to: 10, within: 10.minutes, redirect: :account_path, by: -> { current_user.id }

  def new
    return redirect_to(account_path, alert: t("flash.two_factor.already_enabled")) if current_user.two_factor_enabled?

    session[:pending_otp_secret] ||= User.generate_otp_secret
    @secret = session[:pending_otp_secret]
    @qr_code = RQRCode::QRCode.new(current_user.otp_provisioning_uri(@secret)).as_svg(module_size: 4, standalone: true, use_path: true, color: "000", fill: "fff", offset: 16)
  end

  def create
    secret = session[:pending_otp_secret]
    return redirect_to(new_two_factor_path) unless secret

    @backup_codes = current_user.enable_two_factor!(secret, params[:code])
    if @backup_codes
      session.delete(:pending_otp_secret)
      Activity.record!(:two_factor_enabled, email: current_user.email)
      flash.now[:notice] = t("flash.two_factor.enabled")
      # Asked before anything else (a first admin): on to the overview and
      # its getting started list once the codes are kept.
      @continue_path = root_path if current_user.two_factor_mandatory?
      render :backup_codes
    else
      redirect_to new_two_factor_path, alert: t("flash.two_factor.wrong_setup_code")
    end
  end

  def destroy
    if current_user.two_factor_mandatory?
      return redirect_to(account_path, alert: t("flash.two_factor.mandatory_role", role: current_user.role_label.downcase))
    end
    return redirect_to(account_path, alert: t("flash.two_factor.invalid")) unless current_user.verify_two_factor(params[:code])

    current_user.disable_two_factor!
    Activity.record!(:two_factor_disabled, email: current_user.email)
    redirect_to account_path, notice: t("flash.two_factor.disabled")
  end

  def backup_codes
    return redirect_to(account_path, alert: t("flash.two_factor.invalid")) unless current_user.verify_two_factor(params[:code])

    @backup_codes = current_user.regenerate_backup_codes!
    flash.now[:notice] = t("flash.two_factor.new_codes")
    render :backup_codes
  end
end
