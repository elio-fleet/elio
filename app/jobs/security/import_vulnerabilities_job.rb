# Imports a vulnerability feed uploaded from the settings (closed networks),
# followed by its BackgroundTask. The uploaded copy is removed afterwards.
class ImportVulnerabilitiesJob < ApplicationJob
  runs_in :feeds

  def perform(source, path, task = nil)
    task&.start!
    result = Vulnerabilities::Update.call(source, path: path)
    task&.refresh!(result: result)
  rescue Vulnerabilities::Error => e
    task&.fail!(e.message)
  ensure
    FileUtils.rm_f(path)
  end
end
