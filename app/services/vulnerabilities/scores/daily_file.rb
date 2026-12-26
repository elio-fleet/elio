# A provider that publishes one file a day for every CVE (EPSS, CISA KEV):
# read at most once a day, sooner when CVEs of the fleet were never asked, and
# downloaded only when it changed (ETag, Last-Modified). A file that has not
# changed says nothing new of the CVEs already looked up in it, so the
# condition is dropped when some were not.
module Vulnerabilities::Scores::DailyFile
  EVERY = 20.hours

  private

  # Yields the path of the file; the block returns { cve => row for CveScore.store }.
  def fetch_daily(url, cves)
    return 0 if read_recently? && CveScore.due(provider.key, cves).empty?

    known = CveScore.where(provider_key: provider.key, cve: cves)
    previous = provider.state.dig("validators", url) if known.count == cves.size
    received = Vulnerabilities::Download.open(url, validators: previous) do |path, answer|
      rows = yield path
      CveScore.store(provider.key, cves.map { |cve| rows[cve] || { cve: cve, score: nil } })
      answer
    end
    if received == :not_modified
      known.update_all(fetched_at: Time.current)
      received = previous
    end
    provider.update!(state: provider.state.merge("fetched_at" => Time.current.iso8601, "validators" => { url => received }.compact_blank))
    cves.size
  end

  def read_recently?
    fetched_at = provider.state["fetched_at"]
    fetched_at.present? && Time.zone.parse(fetched_at) > EVERY.ago
  end
end
