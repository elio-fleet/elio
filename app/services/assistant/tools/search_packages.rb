# "Which servers have openssl 3.0.11?"
class Assistant::Tools::SearchPackages < Assistant::Tool
  NAMES_PER_PAGE = 20

  describe "search_packages", "The installed packages whose name contains a text: their versions, repositories and the servers that have each one.", category: "packages",
           properties: { name: SEARCH.merge(description: "Part of the name of the package."), server: SERVER, group: GROUP, page: PAGE }, required: [ :name ]

  def answer(name:, server: nil, group: nil, page: 1)
    servers = servers_in(server: server, group: group)
    # The Docker images are in the same table: list_containers tells them.
    matching = Inventory::Package.search(name).where(server: servers).where.not(manager: "docker")
    names = matching.distinct.order(:name).pluck(:name).partition { |found| found.casecmp?(name.strip) }.flatten
    rows = matching.where(name: Paginator.new(names, page: page, per_page: NAMES_PER_PAGE).records).includes(:server).order(:version).group_by(&:name)
    { **paged(:packages, names, page, per_page: NAMES_PER_PAGE) { |found| { name: found, versions: versions(rows.fetch(found, [])) } },
      reading: coverage(servers, "packages"), url: link(routes.packages_path(q: name)) }
  end

  private

  def versions(rows)
    rows.group_by { |row| [ row.version, row.manager, row.origin, row.available_version, row.security ] }.map do |(version, manager, origin, available, security), list|
      { version: version, manager: manager, repository: (shareable(origin) if origin), update_to: available, security_update: (true if security && available),
        server_count: list.size, **named(:servers, list.map(&:server).sort_by(&:name)) }.compact
    end
  end
end
