# A file imported by hand (closed networks): the feeds of Debian and Ubuntu,
# and the daily or yearly files of the score providers (EPSS, CISA KEV, NVD).
# What it is, and when it was made, are read from its first bytes: a wrong
# file is refused before anything else is read.
#
#   Vulnerabilities::FileImport.new(path).kind   # => "ubuntu", nil when unknown
#   Vulnerabilities::FileImport.new(path).call   # => summary; raises Vulnerabilities::Error
class Vulnerabilities::FileImport
  SCORES = %w[epss kev nvd].freeze
  HEAD = 4.kilobytes
  ISSUE = /\A\s*\{\s*"[^"]+"\s*:\s*\{\s*"(?:CVE|TEMP)-/
  OSV_ENTRY = %r{(?:\A|/)(?:UBUNTU-CVE|USN|LSN)-[^/]*\.json\z}

  # The name of a kind of file, for people.
  def self.label(kind) = Vulnerability::SOURCES[kind] || ScoreProvider::BUILTINS.fetch(kind).name

  # `date`: when the file was made as its sender knows it (the browser, a
  # Last-Modified), used when its content does not say.
  def initialize(path, date: nil)
    @path = path.to_s
    @given_date = date
  end

  def kind
    return @kind if defined?(@kind)

    @kind = if zip? then ("ubuntu" if osv_entries.any?)
    elsif gzip? then { "#model_version" => "epss", "cve,epss" => "epss" }.find { |start, _| head.start_with?(start) }&.last || ("nvd" if head.match?(/"format"\s*:\s*"NVD_CVE"/))
    elsif head.match?(ISSUE) then "debian"
    elsif head.include?('"catalogVersion"') then "kev"
    end
  end

  def date
    found = case kind
    when "ubuntu" then osv_entries.filter_map(&:time).max&.to_s
    when "epss" then head[/score_date:([^,\s]+)/, 1]
    when "kev" then head[/"dateReleased"\s*:\s*"([^"]+)"/, 1]
    when "nvd" then head[/"timestamp"\s*:\s*"([^"]+)"/, 1]
    end
    parse(found) || @given_date
  end

  def call
    raise Vulnerabilities::Error, I18n.t("vulnerabilities_controller.not_recognized") unless kind
    return Vulnerabilities::Update.call(kind, path: @path, file_date: date) unless SCORES.include?(kind)

    import_scores
  end

  private

  def import_scores
    provider = ScoreProvider.all_providers.find { |candidate| candidate.kind == kind }
    cves = Vulnerabilities::Scores.fleet_cves
    count = Vulnerabilities::Scores.fetcher(provider).import(@path, cves)
    provider.update!(last_run_at: Time.current, last_error: nil, state: provider.state.merge("file_date" => date&.iso8601).compact)
    CveRating.refresh!(cves)
    I18n.t("vulnerabilities.file_import.scores", label: provider.name, count: count)
  end

  def magic = @magic ||= File.binread(@path, 2).to_s
  def zip? = magic == "PK"
  def gzip? = magic == "\x1F\x8B".b

  def head
    @head ||= (gzip? ? Zlib::GzipReader.open(@path) { |gzip| gzip.read(HEAD) } : File.binread(@path, HEAD)).to_s.dup.force_encoding(Encoding::UTF_8).scrub("")
  rescue Zlib::Error
    @head = ""
  end

  # The names are in the directory of the archive: nothing is extracted.
  def osv_entries
    @osv_entries ||= Zip::File.open(@path) { |zip| zip.entries.select { |entry| entry.name.match?(OSV_ENTRY) } }
  rescue Zip::Error
    @osv_entries = []
  end

  def parse(text)
    Time.zone.parse(text.to_s)
  rescue ArgumentError
    nil
  end
end
