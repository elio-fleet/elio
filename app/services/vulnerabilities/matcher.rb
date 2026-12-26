# Finds the CVEs affecting a server from its dpkg packages (by source package
# and source version) and the feed of its release: a CVE without a fix yet, or
# fixed in a version newer than the installed one. Replaces the server's
# ServerVulnerability rows of that origin; logs vulnerability_found for the
# fixable ones at the alert severity (AppSetting) that are new since the
# previous match (never on the first one).
module Vulnerabilities::Matcher
  Package = Data.define(:name, :source, :version)

  # Signed packages (Secure Boot) are built from a source package of their
  # own, whose version is not the one of the signed code: grub-efi-amd64-signed
  # 1+2.12+9+deb13u2 signs grub2 2.12-9+deb13u2, shim-signed
  # 1.51~1+deb13u1+16.1-2~deb13u1 signs shim 16.1-2~deb13u1, fwupd-amd64-signed
  # 1:1.7+1 signs fwupd-efi 1:1.7-1, linux-image-* (from linux-signed-amd64
  # 6.12.107+1) are linux 6.12.107-1. The feeds list the CVEs under the signed
  # code: compared as such, "1+2.12…" looked older than grub2's fix 2.12-6.
  #
  # dpkg's Built-Using field names it ("grub2 (= 2.12-9+deb13u2)"); without
  # it (an older inventory, a version offered by apt) the version is deduced
  # from the signed one.
  SIGNED_SOURCES = [
    [ /\Alinux-signed(-.+)?\z/, "linux", ->(version) { version } ], # the binary version is linux's
    [ /\Agrub-efi-.+-signed\z/, "grub2", ->(version) { version.sub(/\A\d+\+/, "").sub("+", "-") } ],
    [ /\Ashim-signed\z/, "shim", ->(version) { version[/\+([^+]*-[^+]*)\z/, 1] || version } ],
    [ /\Afwupd-.+-signed\z/, "fwupd-efi", ->(version) { version.sub(/\+(\d+)\z/, '-\\1') } ]
  ].freeze

  # A dpkg package for the feeds: its source package and source version
  # (the binary ones when absent; the signed code for a signed package).
  def self.package(name, version, source: nil, source_version: nil, built_using: nil)
    source ||= name
    if (signed = signed_source(source, version, built_using))
      return Package.new(name, *signed)
    end

    Package.new(name, source, source_version || version)
  end

  # [source, version] of the code a signed package signs, nil for any other.
  def self.signed_source(source, version, built_using = nil)
    return unless source.end_with?("-signed") || SIGNED_SOURCES.any? { |pattern, _, _| pattern.match?(source) }

    _, unsigned, deduce = SIGNED_SOURCES.find { |pattern, _, _| pattern.match?(source) }
    built = parse_built_using(built_using)
    match = built.find { |name, _| name == unsigned } || (built.first if built.one?)
    return match if match
    return [ unsigned, deduce.call(version) ] if unsigned

    nil
  end

  # The version of the signed code for a version of a signed binary package
  # (an update offered by apt: no Built-Using for it).
  def self.unsigned_version(name, version)
    _, _, deduce = SIGNED_SOURCES.find { |pattern, _, _| pattern.match?(name) }
    deduce ? deduce.call(version) : version
  end

  # "grub2 (= 2.12-9+deb13u2), lzo2 (= 2.10-3)" → [["grub2", "2.12-9+deb13u2"], ["lzo2", "2.10-3"]]
  def self.parse_built_using(text)
    text.to_s.split(",").filter_map { |entry| entry.strip.match(/\A(\S+)\s*\(=\s*([^)\s]+)\s*\)\z/)&.captures }
  end

  # Every server, or after an update of a feed (Vulnerabilities::Update) only
  # the servers of the releases it changed, for the source packages whose
  # entries changed: { ["debian", "bookworm"] => ["openssl"] or :all }.
  def self.call_all(changes = nil)
    return if changes&.empty?

    Server.includes(:inventory_snapshots).find_each do |server|
      next call(server) unless changes

      only = changes[Vulnerabilities.target(server.inventory("os")&.data)]
      call(server, only: only == :all ? nil : only) if only
    end
  end

  # Bumped when the matching itself changes (a new rule for signed packages…):
  # every server is matched again in full at its next inventory.
  VERSION = 1

  # `only`: the source packages to match again, the others keep their rows
  # (every package on the first match of a server).
  #
  # `previous`: after an inventory, its dpkg packages before it (rows of
  # PACKAGE_COLUMNS). Only the source packages whose binaries or versions
  # changed are matched again, none when nothing changed; in full when the
  # last match was not made from that previous list (another release or
  # running kernel, a failed match, a new version of Elio's matching) or when
  # the feed is being updated (VulnerabilityFeed#matching).
  def self.call(server, refresh_health: true, only: nil, previous: nil)
    # Read from the database: during a collection, a copy loaded before it would hold the previous kernel.
    os = Inventory::Snapshot.find_by(server_id: server.id, category: "os")&.data || {}
    target = Vulnerabilities.target(os)
    return unless target

    feed = VulnerabilityFeed.for(target.first)
    return unless feed.releases.include?(target.last)

    current = server.packages.where(manager: "dpkg").pluck(*PACKAGE_COLUMNS)
    basis = basis(target, os["kernel"], current)
    if previous
      only = changed_sources(previous, current) if !feed.matching && server.vulnerabilities_basis == basis(target, os["kernel"], previous)
    elsif server.vulnerabilities_basis != basis
      only = nil
    end
    only = nil if server.vulnerabilities_checked_at.nil?
    unless only&.empty?
      packages = current.map { |name, source, source_version, version| package(name, version, source: source, source_version: source_version) }
      rows = affected(*target, packages, running_kernel: os["kernel"], only: only).map { |row| row.merge(server_id: server.id, origin: "host", image: nil) }
      replace(server, rows, origin: "host", log: server.vulnerabilities_checked_at.present?, only: only)
    end
    # The feed changed meanwhile: this match may hold old entries, the next inventory matches in full.
    basis = nil if previous && (feed.matching || feed_state(feed) != [ feed.refreshed_at, feed.matching ])
    server.update_columns(vulnerabilities_checked_at: Time.current, vulnerabilities_basis: basis)
    server.refresh_health! if refresh_health && !only&.empty?
  end

  PACKAGE_COLUMNS = %i[name source_name source_version version].freeze

  # What a match is computed from, besides the feed: "1|debian|bookworm|6.1.0-25-amd64|<md5 of the packages>".
  def self.basis(target, kernel, packages)
    [ VERSION, *target, kernel, Digest::MD5.hexdigest(packages.map { |row| row.join("\t") }.sort.join("\n")) ].join("|")
  end

  def self.feed_state(feed) = VulnerabilityFeed.where(source: feed.source).pick(:refreshed_at, :matching)

  # The feed packages (sources) whose installed binaries or versions differ
  # between two lists of PACKAGE_COLUMNS rows, those gone included.
  def self.changed_sources(previous, current)
    by_source = lambda do |rows|
      rows.map { |name, source, source_version, version| package(name, version, source: source, source_version: source_version) }
          .group_by(&:source).transform_values { |packages| packages.map { |package| [ package.name, package.version ] }.sort }
    end
    before, after = by_source.(previous), by_source.(current)
    (before.keys | after.keys).reject { |source| before[source] == after[source] }
  end
  private_class_method :basis, :feed_state, :changed_sources

  # CVEs of `packages` (Package) in a feed release: rows without server_id.
  # The oldest installed version of a source counts, except for the kernel:
  # the running one (an old kernel left installed does not run).
  def self.affected(source, release, packages, running_kernel: nil, only: nil)
    by_source = packages.group_by(&:source)
    if running_kernel && (running = by_source["linux"]&.find { |package| package.name == "linux-image-#{running_kernel}" })
      by_source["linux"] = [ running ] + by_source["linux"].reject { |package| package.name.start_with?("linux-image-") }
    end
    return [] if by_source.empty?

    Vulnerability.where(source: source, release: release, package: only ? by_source.keys & only.to_a : by_source.keys)
                 .pluck(:package, :cve, :fixed_version, :severity, :distro_status, :description).filter_map do |package, cve, fixed, severity, status, description|
      installed = by_source.fetch(package).map(&:version).compact.min { |left, right| Inventory::DebianVersion.compare(left, right) }
      next if fixed && installed && !Inventory::DebianVersion.older?(installed, fixed)

      { source: source, cve: cve, source_package: package, packages: by_source.fetch(package).map(&:name).uniq.sort,
        installed_version: installed, fixed_version: fixed, severity: severity, distro_status: status, description: description }
    end
  end

  # Replaces the rows of an origin (and image), only those of the source
  # packages `only` when given, logging the new serious ones when `log` (not
  # on a first match).
  def self.replace(server, rows, origin:, image: :all, log: true, only: nil)
    scope = server.server_vulnerabilities.where(origin: origin)
    scope = scope.where(image: image) unless image == :all
    known = scope.pluck(:cve).to_set
    scope = scope.where(source_package: only.to_a) if only
    rows = with_severity(rows)
    ServerVulnerability.transaction do
      scope.delete_all
      ServerVulnerability.insert_all(rows) if rows.any?
    end
    log_new(server, rows, known) if log
  end

  # The severity of the feed (or scanner) is kept as `distro_severity`; when
  # it did not rate the CVE, the one of its score (CveRating) is used.
  def self.with_severity(rows)
    unrated = rows.select { |row| row[:severity] == "unknown" }.map { |row| row[:cve] }
    ratings = unrated.any? ? CveRating.where(cve: unrated).pluck(:cve, :score).to_h : {}
    rows.map do |row|
      severity = row[:severity] == "unknown" ? CveRating.severity_for(ratings[row[:cve]]) : row[:severity]
      row.merge(distro_severity: row[:severity], severity: severity)
    end
  end

  # Logs vulnerability_found for these CVEs of a server (the fixable ones at
  # its alert severity, or exploited, that were not there before), without
  # those set aside (MutedProblem).
  def self.log_serious(server, cves, origin: nil, image: nil)
    return if cves.empty?

    rows = VulnerabilityAlert.rows(server.server_vulnerabilities).where(cve: cves.to_a)
    rows = rows.where(origin: origin) if origin
    rows = rows.where(image: image) if image
    # One activity for the server's own packages, one per image: they are not
    # fixed the same way.
    rows.group_by(&:image).sort_by { |key, _| key.to_s }.each do |row_image, list|
      ordered = list.sort_by { |row| -Vulnerability.severity_rank(row.severity) }
      Activity.record!(:vulnerability_found, server: server, user: nil, count: ordered.map(&:cve).uniq.size, cves: ordered.map(&:cve).uniq.first(5),
                                             packages: ordered.map(&:source_package).uniq.first(5), image: row_image)
    end
  end

  def self.log_new(server, rows, known)
    minimum = rows.first&.fetch(:origin) == "image" ? VulnerabilityAlert.image_severity_for(server) : VulnerabilityAlert.severity_for(server)
    return if minimum == "none"

    fresh = rows.select { |row| row[:fixed_version] && !known.include?(row[:cve]) }
    return if fresh.empty?

    exploited = CveRating.where(cve: fresh.map { |row| row[:cve] }, exploited: true).pluck(:cve).to_set
    serious = fresh.select { |row| row[:severity].in?(Vulnerability.severities_from(minimum)) || exploited.include?(row[:cve]) }
    return if serious.empty?

    log_serious(server, serious.map { |row| row[:cve] }.to_set, origin: serious.first[:origin], image: serious.first[:image])
  end
  private_class_method :log_new
end
