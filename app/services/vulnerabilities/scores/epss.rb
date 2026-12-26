require "zlib"
require "csv"

# EPSS (FIRST): probability that a CVE is exploited in the next 30 days, and
# its percentile. One daily file of every CVE (≈ 3 MB): only the fleet's are
# kept; a CVE absent from it has no EPSS. `test` asks the EPSS API.
class Vulnerabilities::Scores::Epss < Vulnerabilities::Scores::Base
  include Vulnerabilities::Scores::DailyFile

  FEED = ENV.fetch("ELIO_EPSS_URL", "https://epss.empiricalsecurity.com/epss_scores-current.csv.gz")
  API = "https://api.first.org/data/v1/epss?cve={cve}"

  def fetch(cves)
    wanted = cves.to_set
    fetch_daily(FEED, cves) { |path| rows(path, wanted) }
  rescue Zlib::Error => e
    raise Vulnerabilities::Error, I18n.t("vulnerabilities.scores.epss.unreadable", message: e.message)
  end

  # The daily file, imported by hand.
  def import(path, cves)
    found = rows(path, cves.to_set)
    CveScore.store(provider.key, cves.map { |cve| found[cve] || { cve: cve, score: nil } })
    found.size
  rescue Zlib::Error => e
    raise Vulnerabilities::Error, I18n.t("vulnerabilities.scores.epss.unreadable", message: e.message)
  end

  def lookup(cve)
    body = get(url_for(API, cve)) or return nil
    entry = Array(JSON.parse(body)["data"]).first or return nil
    Score.new(score: entry["epss"].to_f, data: { "percentile" => entry["percentile"].to_f })
  end

  private

  def rows(path, wanted)
    Zlib::GzipReader.open(path) do |gzip|
      gzip.each_line.with_object({}) do |line, rows|
        cve, epss, percentile = line.strip.split(",")
        rows[cve] = { cve: cve, score: epss.to_f, data: { "percentile" => percentile.to_f } } if wanted.include?(cve)
      end
    end
  end
end
