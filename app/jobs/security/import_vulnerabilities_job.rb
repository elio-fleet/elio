# Imports a file of the vulnerability feeds or score providers (closed
# networks): uploaded from the settings (`path`, the copy is removed
# afterwards) or read at an address (`url`, an internal mirror). Followed by
# its BackgroundTask. `source`: no longer read, the content says it.
class ImportVulnerabilitiesJob < ApplicationJob
  runs_in :feeds

  def perform(source, path, task = nil, url: nil, file_date: nil)
    task&.start!
    result = url ? download(url) : Vulnerabilities::FileImport.new(path, date: file_date).call
    task&.refresh!(result: result)
  rescue Vulnerabilities::Error => e
    task&.fail!(e.message)
  rescue StandardError => e # the task never stays "running"
    task&.fail!(I18n.t("run_automation_job.internal_error", class: e.class))
    raise
  ensure
    FileUtils.rm_f(path) if path
  end

  private

  def download(url)
    Vulnerabilities::Download.open(url) do |path, answer|
      return Vulnerabilities::FileImport.new(path, date: file_date(answer["last_modified"])).call
    end
  end

  # nil for a mirror that sends no date, or one that is not an HTTP date.
  def file_date(last_modified)
    Time.httpdate(last_modified) if last_modified
  rescue ArgumentError
    nil
  end
end
