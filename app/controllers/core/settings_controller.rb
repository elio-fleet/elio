class SettingsController < ApplicationController
  require_permission :administer

  THRESHOLDS = Settings::HealthThresholdsController::FIELDS

  def show
    @ssh_key = SshKey.current
    @rotation = KeyRotation.in_progress
    @journal = JournalSize.current
    @configuration = Installation::Configuration.new.groups
    return unless @ssh_key

    @install_guide = KeyInstallGuide.new(@ssh_key, **install_params)
    @key_presence = KeyPresence.new
    @key_reinstallation = KeyReinstallation.new(@ssh_key)
  end

  # The one Save of the General page: default language, note of the fleet, health thresholds,
  # retention and prompt instructions together. Changed thresholds recompute every health.
  def update
    setting = AppSetting.current
    setting.assign_attributes(params.expect(app_setting: [ :default_locale, :fleet_note, :parallel_servers, :connect_timeout, :expected_time_zone, *THRESHOLDS, *AppSetting::RETENTION_FIELDS ]))
    if params.key?(:prompt_instructions)
      setting.prompt_instructions_form = params.permit(prompt_instructions: AppSetting::PROMPT_KINDS)[:prompt_instructions]&.to_h || {}
    end
    thresholds_changed = (setting.changed & THRESHOLDS.map(&:to_s)).any?

    if setting.save
      Server.refresh_health_together! if thresholds_changed
      redirect_to settings_path, notice: t("settings_controller.saved")
    else
      redirect_to settings_path, alert: setting.errors.full_messages.to_sentence
    end
  end

  private

  # Choices of the install command form (GET, nothing is saved).
  def install_params
    (params.permit(install: %i[account username from])[:install]&.to_h || {}).symbolize_keys
  end
end
