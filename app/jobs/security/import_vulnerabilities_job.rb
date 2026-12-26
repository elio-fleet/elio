# Imports a file of the vulnerability feeds or score providers (closed
# networks): uploaded from the settings (`path`, the copy is removed
# afterwards) or read at an address (`url`, an internal mirror). Followed by
# its BackgroundTask. `source`: no longer read, the content says it.
class ImportVulnerabilitiesJob < ApplicationJob
  queue_as :default

  def perform(source, path, task = nil, url: nil, file_date: nil)
    task&.start!
    result = url ? download(url) : Vulnerabilities::FileImport.new(path, date: file_date).call
    task&.refresh!(result: result)
  rescue Vulnerabilities::Error => e
    task&.fail!(e.message)
  ensure
    FileUtils.rm_f(path) if path
  end

  private

  def download(url)
    Vulnerabilities::Download.open(url) do |path, answer|
      date = Time.httpdate(answer["last_modified"]) if answer["last_modified"]
      return Vulnerabilities::FileImport.new(path, date: date).call
    end
  end
end
