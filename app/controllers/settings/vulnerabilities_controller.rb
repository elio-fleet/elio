module Settings
  # Vulnerability feeds (admins): state of each feed, update now, import a
  # file by hand (closed networks), and from which severity a fixable CVE
  # raises an alert.
  class VulnerabilitiesController < ApplicationController
    require_permission :administer

    MAX_IMPORT = 1.gigabyte
    IMPORT_DIR = Rails.root.join("storage", "vulnerabilities")

    def show
      @feeds = Vulnerability::SOURCES.keys.map { |source| VulnerabilityFeed.for(source) }
      @usage = Vulnerabilities.usage
      @automation = Automation.all_kinds.find { |automation| automation.kind == "vulnerabilities_update" }
      @setting = AppSetting.current
      @alert_preview = VulnerabilityAlert.preview
      @providers = ScoreProvider.all_providers
      @coverage = ScoreProvider.coverage
      @fleet_cves = Vulnerabilities::Scores.fleet.distinct.count(:cve)
      @scores_automation = Automation.all_kinds.find { |automation| automation.kind == "cve_scores_update" }
    end

    # Asks the score providers now (the automation, run once).
    def scores
      automation = Automation.all_kinds.find { |candidate| candidate.kind == "cve_scores_update" }
      task, started = automation.start_now!(user: current_user)
      redirect_to task_path(task), notice: started ? t("vulnerabilities_controller.scores_started") : t("flash.already_running")
    end

    def update
      setting = AppSetting.current
      attributes = params.expect(app_setting: [ :vulnerability_alert_severity, score_bands_form: {} ])
      if setting.update(attributes)
        Server.find_each(&:refresh_health!) if setting.saved_change_to_vulnerability_alert_severity?
        redirect_to settings_vulnerabilities_path(anchor: (attributes.key?(:score_bands_form) ? "score-colors" : nil)),
                    notice: attributes.key?(:score_bands_form) ? t("vulnerabilities_controller.colors_saved") : t("vulnerabilities_controller.alerts_saved")
      else
        redirect_to settings_vulnerabilities_path, alert: setting.errors.full_messages.to_sentence
      end
    end

    # Downloads the feeds now (the daily automation, run once).
    def refresh
      automation = Automation.all_kinds.find { |candidate| candidate.kind == "vulnerabilities_update" }
      task, started = automation.start_now!(user: current_user)
      redirect_to task_path(task), notice: started ? t("vulnerabilities_controller.refresh_started") : t("flash.already_running")
    end

    # A file sent by the browser, or read at the address of an internal mirror;
    # what it is comes from its content (Vulnerabilities::FileImport).
    def import
      return import_url(params[:url].to_s.strip) if params[:url].present?

      file = params[:file]
      return redirect_to(settings_vulnerabilities_path, alert: t("vulnerabilities_controller.choose_file")) unless file.respond_to?(:path)
      return redirect_to(settings_vulnerabilities_path, alert: t("vulnerabilities_controller.too_large")) if file.size > MAX_IMPORT

      kind = Vulnerabilities::FileImport.new(file.path).kind
      return redirect_to(settings_vulnerabilities_path, alert: t("vulnerabilities_controller.not_recognized")) unless kind

      FileUtils.mkdir_p(IMPORT_DIR)
      path = IMPORT_DIR.join("import-#{SecureRandom.hex(8)}")
      FileUtils.cp(file.path, path)
      start_import(Vulnerabilities::FileImport.label(kind)) { |task| ImportVulnerabilitiesJob.perform_later(kind, path.to_s, task, file_date: sent_file_date) }
    end

    private

    def import_url(url)
      uri = URI.parse(url)
      return redirect_to(settings_vulnerabilities_path, alert: t("vulnerabilities_controller.bad_url")) unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil?

      start_import([ uri.host, File.basename(uri.path) ].compact_blank.join(" / ")) { |task| ImportVulnerabilitiesJob.perform_later(nil, nil, task, url: url) }
    rescue URI::InvalidURIError
      redirect_to settings_vulnerabilities_path, alert: t("vulnerabilities_controller.bad_url")
    end

    def start_import(name)
      task = BackgroundTask.enqueue!(kind: "vulnerabilities", label: LocalizedText.part("vulnerabilities_controller.import_label", fetch: name), servers: [], user: current_user)
      yield task
      redirect_to task_path(task), notice: t("vulnerabilities_controller.import_started", fetch: name)
    end

    # The date of the file on the computer that sends it (file_date_controller.js, milliseconds).
    def sent_file_date
      milliseconds = params[:file_date].to_s
      Time.zone.at(milliseconds.to_i / 1000) if milliseconds.match?(/\A\d{12,13}\z/)
    end
  end
end
