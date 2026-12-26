# CISA KEV: the catalog of the vulnerabilities exploited in the wild (≈ 1.5 MB
# JSON, daily). A CVE of the fleet in it gets score 1 and the date it was
# added (and whether ransomware uses it); the others score nil.
class Vulnerabilities::Scores::Kev < Vulnerabilities::Scores::Base
  include Vulnerabilities::Scores::DailyFile

  FEED = ENV.fetch("ELIO_KEV_URL", "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json")

  def fetch(cves)
    fetch_daily(FEED, cves) { |path| read(path).slice(*cves).to_h { |cve, score| [ cve, { cve: cve, **score.to_h } ] } }
  end

  # The catalog, imported by hand.
  def import(path, cves)
    found = read(path).slice(*cves)
    CveScore.store(provider.key, cves.map { |cve| { cve: cve, **(found[cve]&.to_h || { score: nil }) } })
    found.size
  end

  def lookup(cve) = catalog[cve]

  def catalog
    @catalog ||= Vulnerabilities::Download.open(FEED) { |path| read(path) }
  end

  private

  # { cve => Score }
  def read(path)
    Array(JSON.parse(File.read(path))["vulnerabilities"]).to_h do |entry|
      [ entry["cveID"], Score.new(score: 1, data: { "date_added" => entry["dateAdded"], "ransomware" => entry["knownRansomwareCampaignUse"] == "Known",
                                                   "name" => entry["vulnerabilityName"] }) ]
    end
  rescue JSON::ParserError => e
    raise Vulnerabilities::Error, I18n.t("vulnerabilities.scores.kev.unreadable", truncate: (e.message.truncate(120)))
  end
end
