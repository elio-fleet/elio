# The Docker containers, with what their image has to update.
class Assistant::Tools::ListContainers < Assistant::Tool
  SHOW = [ *Inventory::ContainerKind::ALL, "updates" ].freeze

  describe "list_containers", "The Docker containers of the servers: image, state, restarts, health, published ports, volumes, and the newer version of their image.", category: "docker",
           properties: { server: SERVER, group: GROUP, search: SEARCH.merge(description: "Part of the name, the image, the Compose project or the name of the server."),
                         show: { type: "string", enum: SHOW, description: "trouble: restarting in a loop, unhealthy or stopped for long; host_access: privileged or with the Docker socket; " \
                                                                          "public: a port published on every interface of the server (not necessarily reachable from the Internet); updates: a newer image exists." }, page: PAGE }

  def answer(server: nil, group: nil, search: nil, show: nil, page: 1)
    servers = servers_in(server: server, group: group)
    containers = servers.flat_map { |one| containers_of(one) }
    @updates = ImageUpdate.for_images(containers.filter_map(&:last))
    containers.select! { |one, container, _| text_found?(search, one.name, container.values_at("name", "image", "project", "service")) } if search
    containers.select! { |_, container, image| show == "updates" ? newer?(image) : Inventory::ContainerKind.match?(container, show) } if show
    containers.sort_by! { |one, container, _| [ Inventory::ContainerKind.match?(container, "trouble") ? 0 : 1, one.name.downcase, container["name"].to_s ] }
    { **paged(:containers, containers, page) { |one, container, image| shareable(row(one, container, image)) }, reading: coverage(servers, "docker"),
      **named(:servers_where_docker_is_unreadable, servers.select { |one| one.inventory("docker")&.data&.dig("docker") == "unreadable" }),
      url: link(routes.docker_path(tab: "containers")) }
  end

  private

  # [[server, container, its image]]
  def containers_of(server)
    data = server.inventory("docker")&.data || {}
    images = Array(data["images"]).index_by { |image| image["id"] }
    Array(data["containers"]).map { |container| [ server, container, images[container["image_id"]] ] }
  end

  def newer?(image) = image.present? && ImageUpdate.state_for(image, @updates) == :available

  def row(server, container, image)
    { server: server.name, **container.slice("name", "image", "state", "health", "restarts", "looping", "stopped_long", "exit_code", "started_at", "finished_at",
                                             "restart_policy", "project", "service", "privileged", "docker_socket", "networks", "mounts").symbolize_keys,
      ports: Array(container["ports"]).map { |port| reads?(:addresses) ? port : port.except("address") }.presence, newer_image: (update(image) if newer?(image)) }.compact
  end

  # `version`: a newer fix of the same version; without it, the tag itself was published again.
  def update(image)
    update = @updates[image["tags"].first]
    { version: update.latest_patch.presence, same_tag_published_again: (true if update.latest_patch.blank?), newest_in_major: update.latest_in_major.presence,
      published_at: time(update.published_on), release_notes: update.release_notes_url, checked_at: time(update.checked_at) }.compact
  end
end
