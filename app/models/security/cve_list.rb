# The vulnerabilities of a scope, one row per CVE (worst severity, packages,
# servers and images touched), aggregated in SQL: a big fleet has tens of
# thousands of ServerVulnerability rows. By package: PackageVulnerabilities.
#
#   CveList.new(ServerVulnerability.host.fixable).rows
class CveList
  Row = Data.define(:cve, :severity, :packages, :servers, :images, :fixable, :description, :source, :distro_status) do
    # Fixable and most serious first.
    def rank = [ fixable ? 0 : 1, -Vulnerability.severity_rank(severity), -servers.size, cve ]
    def url = Vulnerability.url(cve, source)
  end

  def initialize(scope)
    @scope = scope
  end

  # In no order: see Row#rank and #by_epss.
  def rows
    @rows ||= begin
      values = @scope.group(:cve).pluck(
        :cve, PackageVulnerabilities::WORST_SEVERITY,
        Arel.sql("ARRAY_AGG(DISTINCT server_vulnerabilities.source_package)"), Arel.sql("ARRAY_AGG(DISTINCT server_vulnerabilities.server_id)"),
        Arel.sql("ARRAY_AGG(DISTINCT server_vulnerabilities.image) FILTER (WHERE server_vulnerabilities.image IS NOT NULL)"),
        Arel.sql("BOOL_OR(server_vulnerabilities.fixed_version IS NOT NULL)"), Arel.sql("MAX(server_vulnerabilities.description)"), Arel.sql("MIN(server_vulnerabilities.source)"),
        Arel.sql("MAX(server_vulnerabilities.distro_status) FILTER (WHERE server_vulnerabilities.fixed_version IS NULL)")
      )
      servers = Server.where(id: values.flat_map { |row| row[3] }.uniq).index_by(&:id)
      values.map do |cve, severity, packages, server_ids, images, fixable, description, source, distro_status|
        Row.new(cve: cve, severity: severity, packages: packages.sort, servers: server_ids.filter_map { |id| servers[id] }.sort_by(&:name),
                images: Array(images).sort, fixable: fixable, description: description, source: source,
                distro_status: (distro_status unless fixable))
      end
    end
  end

  def ranked = rows.sort_by(&:rank)

  # Most likely exploited first; a CVE without an EPSS goes last, in the usual order.
  def by_epss
    epss = CveRating.where(cve: rows.map(&:cve)).where.not(epss: nil).pluck(:cve, :epss).to_h
    rows.sort_by { |row| [ -epss.fetch(row.cve, -1), *row.rank ] }
  end
end
