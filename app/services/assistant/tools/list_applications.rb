# What Coolify runs: applications, services and databases.
class Assistant::Tools::ListApplications < Assistant::Tool
  describe "list_applications", "The applications, services and databases of Coolify: state, server, project, domains, running commit, last deployment, state of the backups.", category: "extensions",
           properties: { server: SERVER, kind: { type: "string", enum: CoolifyResource::RESOURCE_KINDS }, search: SEARCH.merge(description: "Part of the name, of the project, of a domain or of the name of the server, or a commit (7 characters or more)."),
                         problems_only: { type: "boolean", description: "Only those stopped, unhealthy, whose last deployment failed, or whose backup failed or is late." }, page: PAGE }

  def self.available?(categories) = super && Integration.enabled?(:coolify)

  def answer(server: nil, kind: nil, search: nil, problems_only: false, page: 1)
    resources = CoolifyResource.resources.includes(:server, :connection).ordered
    resources = resources.where(server: find_server(server)) if server
    resources = resources.where(kind: kind) if kind
    resources = resources.to_a
    resources.select! { |resource| text_found?(search, resource.name, resource.data["project"], resource.server&.name, *(resource.domains if reads?(:addresses))) || resource.runs_commit?(search) } if search
    resources.select! { |resource| problem?(resource) } if problems_only
    { **paged(:applications, resources, page) { |resource| shareable(row(resource)) },
      synchronized_at: time(resources.filter_map { |resource| resource.connection.last_synced_at }.min), url: link(routes.coolify_path) }
  end

  private

  def problem?(resource) = resource.stopped? || resource.unhealthy? || resource.deploy_failed? || resource.backup_state(max_age).in?(%i[failed late])

  def max_age = @max_age ||= Integration.find_by(kind: "coolify").value(:backup_max_age_hours).to_f.nonzero? || 26

  def row(resource)
    data = resource.data
    { name: resource.name, kind: resource.kind, state: resource.state, health: resource.health, server: resource.server&.name, team: resource.connection.label,
      project: data["project"], environment: data["environment"], domains: (resource.domains.presence if reads?(:addresses)), engine: data["engine"], git_branch: data["git_branch"],
      running_commit: resource.current_commit, last_deployment: resource.last_deployment&.slice("status", "commit", "message", "at", "finished_at"),
      backups: resource.backup_state(max_age)&.to_s, last_successful_backup_at: (time(resource.last_success_at) if resource.kind == "database") }.compact
  end
end
