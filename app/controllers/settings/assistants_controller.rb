module Settings
  # The access of AI assistants (admins): on or off, and the categories of
  # data they may read (Assistant).
  class AssistantsController < ApplicationController
    require_permission :administer

    def show
      @setting = AppSetting.current
    end

    def update
      setting = AppSetting.current
      attributes = params.expect(app_setting: [ :assistant_enabled, assistant_categories: [] ])
      if setting.update(attributes.reverse_merge(assistant_categories: []))
        if setting.saved_change_to_assistant_enabled? || (setting.assistant_enabled? && setting.saved_change_to_assistant_categories?)
          Activity.record!(:assistant_access_changed, enabled: setting.assistant_enabled?, categories: setting.assistant_categories)
        end
        redirect_to settings_assistant_path, notice: t("assistants_controller.saved")
      else
        redirect_to settings_assistant_path, alert: setting.errors.full_messages.to_sentence
      end
    end
  end
end
