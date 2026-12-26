# Elio's own key: generated once (POST), then regenerated in an emergency from
# its own page (GET new), which explains what it cuts and asks again for a
# two-factor code, or for the password of an admin without 2FA.
class SshKeysController < ApplicationController
  require_permission :administer
  throttle only: :create, to: 10, within: 1.minute, redirect: :settings_path

  def new
    return redirect_to(settings_path) unless SshKey.exists?

    prepare
  end

  def create
    regenerated = SshKey.exists?
    if regenerated && !confirmed?
      @refused = true
      prepare
      return render(:new, status: :unprocessable_entity)
    end

    SshKey.generate!
    Activity.record!(:ssh_key_generated, regenerated: regenerated)
    tell_admins if regenerated
    redirect_to settings_path, notice: regenerated ? t("ssh_keys_controller.regenerated") : t("ssh_keys_controller.generated")
  end

  private

  def prepare
    @servers_count = Server.count
    @rotation = KeyRotation.in_progress
  end

  def confirmed?
    return current_user.verify_two_factor(params[:code]).present? if current_user.two_factor_enabled?

    current_user.valid_password?(params[:password].to_s)
  end

  # Every admin, the author included: if it was not them, they learn it at once.
  def tell_admins
    return unless Rails.configuration.x.mail_enabled

    User.active.admin.find_each do |admin|
      AccountMailer.elio_key_regenerated(admin, by: current_user.email, ip: request.remote_ip, at: Time.current).deliver_later
    end
  end
end
