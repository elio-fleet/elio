# The CVEs of the fleet, by CVE or by package to update.
class Assistant::Tools::ListVulnerabilities < Assistant::Tool
  describe "list_vulnerabilities", "The vulnerabilities (CVE) of the servers, those with a fix and the most serious first. by=package tells what to update and how many CVEs it fixes; " \
                                   "by=cve tells each CVE.", category: "vulnerabilities",
           properties: { by: { type: "string", enum: %w[package cve], description: "Default: package." }, server: SERVER, group: GROUP,
                         severity: { type: "string", enum: Vulnerability::SEVERITIES.keys, description: "This severity or a more serious one." },
                         fixable: { type: "boolean", description: "Only those with a fix." }, exploited: { type: "boolean", description: "Only those known to be exploited (CISA KEV)." },
                         origin: { type: "string", enum: ServerVulnerability::ORIGINS.keys, description: "host (default): packages of the servers; image: packages of the Docker images." },
                         search: SEARCH.merge(description: "Part of a CVE id or of a package name."), page: PAGE }

  def answer(by: "package", server: nil, group: nil, severity: nil, fixable: false, exploited: false, origin: "host", search: nil, page: 1)
    raise Refused, "The Docker images are not shared with the assistants on this Elio." if origin == "image" && !reads?(:docker)

    servers = servers_in(server: server, group: group)
    scope = ServerVulnerability.where(server: servers, origin: origin)
    scope = scope.at_least(severity) if severity
    scope = scope.fixable if fixable
    scope = scope.where(cve: CveRating.where(exploited: true).select(:cve)) if exploited
    scope = scope.search(search) if search
    { cve_count: scope.distinct.count(:cve), fixable_cve_count: scope.fixable.distinct.count(:cve), **(by == "cve" ? cves(scope, page) : packages(scope, page)),
      feeds_refreshed_at: time(VulnerabilityFeed.maximum(:refreshed_at)), reading: coverage(servers, "packages"),
      url: link(routes.vulnerabilities_path(origin: origin, server: (servers.sole.id if server))) }
  end

  private

  def cves(scope, page)
    rows = CveList.new(scope).ranked
    ratings = CveRating.for(Paginator.new(rows, page: page, per_page: PER_PAGE).records.map(&:cve))
    paged(:cves, rows, page) do |row|
      rating = ratings[row.cve]
      { cve: row.cve, severity: row.severity, score: rating&.score&.to_f, epss: rating&.epss&.to_f, exploited: (true if rating&.exploited), fixable: row.fixable,
        packages: row.packages, images: shareable(row.images).presence, server_count: row.servers.size, **named(:servers, row.servers) }.compact
    end
  end

  def packages(scope, page)
    paged(:packages, PackageVulnerabilities.new(scope).groups, page) do |group|
      { package: group.source_package, image: shareable(group.image), severity: group.severity, cve_count: group.count, fixable_cve_count: group.fixable_count, by_severity: group.by_severity,
        exploited_count: group.exploited_count.nonzero?, highest_score: group.max_score&.to_f, installed: group.installed_version, fixed_in: group.target_version,
        reboot_needed: (true if group.reboot? && group.target_version), server_count: group.servers.size, **named(:servers, group.servers) }.compact
    end
  end
end
