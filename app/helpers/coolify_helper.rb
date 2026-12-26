# Display of what the Coolify extension reads (CoolifyResource): state,
# kind, deployed version, domains, and the resource behind a container.
module CoolifyHelper
  # running:healthy → good "Running · healthy"; running without a health check → neutral; unhealthy / restarting → warn; exited → crit.
  def coolify_state_badge(resource)
    key = coolify_state_key(resource)
    tone = { "healthy" => :good, "running" => :neutral, "unhealthy" => :warn, "restarting" => :warn, "stopped" => :crit }.fetch(key, :neutral)
    status_badge(tone, t("coolify_helper.states.#{key}"), class: "coolify-state", data: { state: key }, title: resource.status)
  end

  def coolify_state_key(resource)
    if resource.stopped? then "stopped"
    elsif resource.unhealthy? then "unhealthy"
    elsif resource.state == "restarting" then "restarting"
    elsif resource.running? && resource.health == "healthy" then "healthy"
    elsif resource.running? then "running"
    else "other"
    end
  end

  # "Application · Dockerfile", "Service", "Service · PostgreSQL" (its databases), "Database · PostgreSQL"
  def coolify_kind_detail(resource)
    detail = case resource.kind
    when "application" then t("coolify_helper.build_packs.#{resource.data["build_pack"]}", default: resource.data["build_pack"].to_s.capitalize.presence)
    when "database" then coolify_engine(resource.data["engine"])
    when "service" then resource.service_databases.filter_map { |database| coolify_engine(database["engine"]) }.uniq.join(", ")
    end
    [ resource.kind_label, detail ].compact_blank.join(" · ")
  end

  def coolify_engine(engine) = engine.present? ? t("coolify_helper.engines.#{engine}", default: engine.to_s.capitalize) : nil

  # What runs: "main @ 623a4be" for an application built from git ("main" when Coolify only says HEAD), else the image(s).
  def coolify_version(resource)
    data = resource.data
    if data["git_branch"]
      commit = data["git_commit"].to_s.first(7)
      return commit.in?([ "", "HEAD" ]) ? data["git_branch"] : "#{data["git_branch"]} @ #{commit}"
    end

    (Array(data["images"]).first || data["image"]).presence
  end

  # The resource's page in its Coolify instance, or nil.
  def coolify_url(resource) = resource.coolify_url

  # The page of a deployment (its logs) in the Coolify instance, or nil.
  def coolify_deployment_url(resource, deployment)
    base = coolify_url(resource) or return
    uuid = deployment["uuid"].to_s
    "#{base}/deployment/#{uuid}" if uuid.match?(/\A[\w-]+\z/)
  end

  # "il y a 5 h" + a "failed" badge, for the last deployment of an application.
  def coolify_last_deploy(resource)
    deployment = resource.last_deployment or return tag.span("—", class: "text-ink-3")

    at = deployment["finished_at"] || deployment["at"]
    safe_join([ (relative_time_tag(Time.zone.parse(at)) if at),
                (status_badge(:crit, t("integrations.coolify.server_tab.deploy_failed"), class: "ml-1 deploy-failed") if deployment["status"] == "failed") ].compact)
  end

  # The domains, those whose DNS does not point here (DomainCheck) in orange with the reason in a title,
  # each followed by the Uptime Kuma probe that watches it (if any).
  def coolify_domain_links(resource, limit: 2, check: nil)
    domains = resource.domains
    return tag.span(t("coolify_helper.no_domain"), class: "text-ink-3") if domains.empty?

    states = check ? check.for(resource).index_by(&:name) : {}
    links = domains.first(limit).map do |domain|
      found = states[Integrations::Coolify::DomainCheck.host(domain)]
      if found&.state.in?(%i[elsewhere missing])
        title = found.state == :missing ? t("coolify_helper.dns_missing") : t("coolify_helper.dns_elsewhere", targets: found.targets.join(", "))
        link_to(domain, "https://#{domain}", class: "coolify-domain text-warn-ink underline decoration-dotted", target: "_blank", rel: "noopener", title: title, data: { dns: found.state })
      else
        link_to(domain, "https://#{domain}", class: "coolify-domain text-accent hover:underline", target: "_blank", rel: "noopener", data: { dns: found&.state })
      end
    end
    links = links.each_with_index.map do |link, index|
      monitor = UptimeKumaMonitor.for_host(coolify_monitors, Integrations::Coolify::DomainCheck.host(domains[index]))
      monitor ? safe_join([ link, coolify_domain_monitor(monitor) ]) : link
    end
    links << tag.span("+#{domains.size - limit}", class: "text-ink-3", title: domains.drop(limit).join(", ")) if domains.size > limit
    safe_join(links, ", ")
  end

  # The probe of a domain: a signal icon coloured by its state, to the Probes page.
  def coolify_domain_monitor(monitor)
    label = t("coolify_helper.monitored", name: monitor.name, state: t("uptime_kuma_helper.states.#{monitor.state}").downcase)
    tone = { "up" => "text-good-ink", "down" => "text-crit-ink", "pending" => "text-warn-ink" }.fetch(monitor.state, "text-ink-3")
    link_to monitors_path(q: monitor.name), class: "coolify-monitor ml-1 inline-flex align-text-bottom #{tone}", title: label, aria: { label: label },
                                            data: { state: monitor.state, turbo_frame: "_top" } do
      icon(:signal, class: "h-3.5 w-3.5")
    end
  end

  # Every Uptime Kuma probe, read once per page (none while the extension is off).
  def coolify_monitors
    @coolify_monitors ||= Integration.enabled?(:uptime_kuma) ? UptimeKumaMonitor.all.to_a : []
  end

  # "n8n › postgresql": the part of a resource made of several containers (its Compose service, or for a
  # Coolify service the start of the name, "<part>-<service uuid>"), else the resource's name.
  def coolify_container_label(resource, container)
    name = container["name"].to_s
    part = container["service"].presence
    part ||= name.delete_suffix("-#{resource.uuid}") if resource.kind == "service" && name.end_with?("-#{resource.uuid}")
    part.present? && part != resource.name ? "#{resource.name} › #{part}" : resource.name
  end

  # For the Docker card: container → its Coolify resource. Coolify names a
  # container after the resource's uuid ("<uuid>-20261108T120000", "<uuid>",
  # "<service>-<uuid>"), or uses it as the Compose project.
  def coolify_resource_finder(server)
    resources = server.coolify_resources.resources.to_a
    return ->(_container) { nil } if resources.empty?

    ->(container) { CoolifyResource.for_container(resources, container) }
  end

  # "[Coolify] n8n" for a port published by a container of a Coolify resource, else nil.
  def coolify_port_owner(port, server)
    return unless port.container && coolify_enabled?

    @coolify_finders ||= {}
    resource = (@coolify_finders[server.id] ||= coolify_resource_finder(server)).call("name" => port.container)
    safe_join([ source_tag("Coolify"), " ", tag.span(resource.name, class: "coolify-port-owner", title: port.container) ]) if resource
  end

  # The names of containers as a reader knows them: "n8n › postgresql" for
  # those of a Coolify resource (once each), else the container's own name.
  def coolify_container_names(server, containers)
    return containers.map { |container| container["name"] } unless coolify_enabled?

    find = (@coolify_finders ||= {})[server.id] ||= coolify_resource_finder(server)
    containers.map { |container| (resource = find.call(container)) ? coolify_container_label(resource, container) : container["name"] }.uniq
  end

  # The Coolify resource whose domain a probe checks, else nil.
  def coolify_monitored_resource(monitor)
    return unless coolify_enabled?

    @coolify_by_host ||= CoolifyResource.resources.ordered.each_with_object({}) do |resource, hosts|
      resource.domains.each { |domain| (host = Integrations::Coolify::DomainCheck.host(domain)) && (hosts[host] ||= resource) }
    end
    @coolify_by_host[monitor.url_host.to_s.downcase] || @coolify_by_host[monitor.hostname.to_s.downcase]
  end

  # { server id => its Coolify projects }, read once for the fleet list.
  def coolify_projects(server)
    return [] unless coolify_enabled?

    @coolify_projects ||= CoolifyResource.resources.attached.distinct.pluck(:server_id, Arel.sql("coolify_resources.data->>'project'"))
                                         .select(&:last).group_by(&:first).transform_values { |rows| rows.map(&:last).sort_by(&:downcase) }
    @coolify_projects.fetch(server.id, [])
  end

  # Image CVEs of the resources of a server: { image => [ CVEs, those with a fix ] }.
  def coolify_image_cves(server)
    server.server_vulnerabilities.images.group(:image).pluck(:image, Arel.sql("COUNT(DISTINCT cve)"), Arel.sql("COUNT(DISTINCT cve) FILTER (WHERE fixed_version IS NOT NULL)"))
          .to_h { |image, total, fixable| [ image, [ total, fixable ] ] }
  end

  def coolify_enabled? = defined?(@coolify_enabled) ? @coolify_enabled : (@coolify_enabled = Integration.enabled?(:coolify))
end
