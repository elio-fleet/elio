require "test_helper"

class FileImportTest < ActiveSupport::TestCase
  include VulnerabilityHelpers

  def import(path, date: nil) = Vulnerabilities::FileImport.new(path, date: date)

  def score_file(name) = file_fixture("scores/#{name}").to_s

  def fleet_cve(cve)
    servers(:web).server_vulnerabilities.create!(origin: "host", source: "debian", cve: cve, source_package: "openssh", packages: [ "openssh-server" ], installed_version: "1", severity: "high")
  end

  test "each file is known by its content, with its date" do
    given = Time.zone.parse("2026-01-02")
    files = { "debian" => debian_tracker_path, "ubuntu" => ubuntu_osv_zip, "epss" => score_file("epss.csv.gz"), "kev" => score_file("kev.json"), "nvd" => score_file("nvdcve-2.0-2024.json.gz") }
    assert_equal files.keys, files.values.map { |path| import(path).kind }
    assert_equal [ "2026-10-31", "2026-10-30", "2026-11-01" ], %w[epss kev nvd].map { |kind| import(files[kind]).date.to_date.iso8601 }
    assert import(files["ubuntu"]).date, "the newest record of the archive"
    assert_nil import(files["debian"]).date
    assert_equal given, import(files["debian"], date: given).date
  end

  test "what is not one of them is refused before it is read" do
    Dir.mktmpdir do |dir|
      { "other.json" => %({"packages": [1, 2]}), "text.txt" => "hello", "empty" => "", "broken.gz" => "\x1F\x8Bnope", "broken.zip" => "PK nope" }.each do |name, content|
        path = File.join(dir, name)
        File.binwrite(path, content)
        assert_nil import(path).kind, name
        assert_raises(Vulnerabilities::Error, name) { import(path).call }
      end
      zip = File.join(dir, "photos.zip")
      Zip::File.open(zip, create: true) { |archive| archive.get_output_stream("holidays.json") { |io| io.write("{}") } }
      assert_nil import(zip).kind
    end
  end

  test "an Ubuntu archive imported by hand replaces the feed, with the date of its records" do
    record_os(servers(:web), id: "ubuntu", codename: "noble", version_id: "24.04")
    assert_match "Ubuntu (OSV)", import(ubuntu_osv_zip).call
    feed = VulnerabilityFeed.for("ubuntu")
    assert_equal [ "import", %w[24.04] ], [ feed.origin, feed.releases ]
    assert feed.file_date
    feed.update!(file_date: 10.days.ago)
    assert feed.old_file?
  end

  test "the files of EPSS, KEV and the NVD give the scores of the fleet, without any download" do
    fleet_cve("CVE-2024-6387")
    results = %w[epss.csv.gz kev.json nvdcve-2.0-2024.json.gz].map { |name| import(score_file(name)).call }
    assert_equal "EPSS (FIRST) : 1 CVE du parc trouvée dans le fichier", results.first
    scores = CveScore.where(cve: "CVE-2024-6387").pluck(:provider_key, :score).to_h.transform_values(&:to_f)
    assert_equal({ "epss" => 0.99506, "kev" => 1.0, "nvd" => 8.1 }, scores)
    rating = CveRating.find_by!(cve: "CVE-2024-6387")
    assert rating.exploited
    provider = ScoreProvider.find_by!(key: "epss")
    assert_equal [ "2026-10-31", nil ], [ provider.state["file_date"].to_date.iso8601, provider.last_error ]
  end
end
