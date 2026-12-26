# Hides the setup steps of the overview while only the optional ones are left
# (OnboardingChecklist).
class Settings::OnboardingsController < ApplicationController
  require_permission :administer

  def destroy
    AppSetting.current.update!(onboarding_hidden_at: Time.current)
    redirect_to root_path, notice: t("settings.onboardings_controller.hidden"), status: :see_other
  end
end
