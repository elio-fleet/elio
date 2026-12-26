module Settings
  # Docker (admins): which alerts the containers and images raise, the
  # accounts of the private registries (DockerRegistriesController), and the
  # registry check run now.
  class DockerController < ApplicationController
    require_permission :administer

    ALERTS = %i[docker_alert_unhealthy docker_alert_restarts docker_alert_updates image_vulnerability_alert_severity].freeze

    def show
      @setting = AppSetting.current
      @registries = ImageRegistry::Credentials.all.transform_values(&:first)
      @automation = Automation.all_kinds.find { |automation| automation.kind == "docker_image_updates" }
      @updates = ImageUpdate.order(checked_at: :desc).limit(200).to_a
    end

    def update
      AppSetting.current.update!(params.expect(app_setting: ALERTS))
      Server.refresh_health_together!(Server.where(id: Inventory::Snapshot.where(category: "docker").select(:server_id)))
      redirect_to settings_docker_path, notice: t("docker_controller.saved")
    end

    def check
      automation = Automation.all_kinds.find { |candidate| candidate.kind == "docker_image_updates" }
      task, started = automation.start_now!(user: current_user)
      redirect_to task_path(task), notice: started ? t("docker_controller.check_started") : t("flash.already_running")
    end
  end
end
