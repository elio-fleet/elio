# What needs attention on the fleet, most serious first, for the "À traiter"
# list of the overview: unreachable servers, health concerns (or a refused
# Elio key), unknown keys, pending security updates, servers never inventoried;
# then, apart (docker_items), Docker: the servers whose Docker is to watch or
# critical (Inventory::DockerStatus) and the fixable CVEs of the images.
# Each item names its action ("See the disks", or the page with the command
# that fixes it), the servers it is about and, for a server's problem, since
# when it has been there (ProblemSince, nil when the journal does not say).
# Servers must come with their inventory snapshots loaded.
class AttentionList
  Item = Data.define(:tone, :icon, :subject, :text, :action, :path, :servers, :since) do
    def initialize(tone:, icon:, subject:, text:, action:, path:, servers: [], since: nil)
      super
    end
  end

  # The action of a health reason: its label (attention_list.actions.<key>), the
  # tab it opens, its anchor and other parameters. The CVEs open the view by
  # package of the fixable ones, where each package unfolds to its command.
  FIXES = [ :fixes, "vulnerabilities", nil, { view: "packages", fixable: 1 } ].freeze
  REASON_ACTIONS = {
    "disk" => [ :disks, nil, "disks" ], "inodes" => [ :disks, nil, "disks" ], "memory" => [ :health, nil, "server-health-details" ], "load" => [ :health, nil, "server-health-details" ],
    "swap" => [ :health, nil, "server-health-details" ], "oom_kills" => [ :health, nil, "server-health-details" ],
    "package_lists_old" => [ :health, nil, "server-health-details" ],
    "vulnerability" => FIXES, "vulnerabilities" => FIXES,
    "service_failed" => [ :services, "services" ], "services_failed" => [ :services, "services" ],
    "units_failed" => [ :services, "services" ], "units_failed_more" => [ :services, "services" ],
    "timer_failed" => [ :schedules, "schedules" ], "timers_failed" => [ :schedules, "schedules" ], "timer_late" => [ :schedules, "schedules" ], "timers_late" => [ :schedules, "schedules" ],
    "reboot_required" => [ :updates, "packages" ], "clock" => [ :health, nil, "server-health-details" ], "unsupported" => [ :system, nil, "server-system" ],
    "key_refused" => [ :connection, nil, "server-health" ],
    "port_unexpected" => [ :ports, "ports" ], "ports_unexpected" => [ :ports, "ports" ]
  }.freeze

  TONE_ORDER = { "crit" => 0, "warn" => 1, "info" => 2 }.freeze

  # Reasons already summed up for the whole fleet by one item (the fixable CVEs
  # of the servers, of the images): not repeated on the line of each server.
  VULNERABILITY_REASONS = %w[health.vulnerability health.vulnerabilities].freeze
  IMAGE_VULNERABILITY_REASONS = %w[health.image_vulnerabilities].freeze

  def initialize(servers, insights:, summary:, administrator: false, routes: Rails.application.routes.url_helpers)
    @servers = servers.to_a
    @insights = insights
    @summary = summary
    @administrator = administrator
    @routes = routes
    @since = ProblemSince.new(@servers)
  end

  # The named action of a health (or Docker) reason of a server: [label, path], or a plain "See".
  def self.action_for(server, reason, routes = Rails.application.routes.url_helpers)
    key = reason["key"].to_s
    return [ I18n.t("attention_list.see_docker"), routes.server_path(server, tab: "docker") ] if key.start_with?("health.container", "health.image")

    # Without a tab in its address, the page of a server opens the last one read.
    label, tab, anchor, params = REASON_ACTIONS[key.delete_prefix("health.")] || EXTENSION_ACTIONS.find { |prefix, _| key.start_with?(prefix) }&.last
    return [ I18n.t("attention_list.see"), routes.server_path(server, tab: "overview", anchor: "server-attention") ] unless label

    [ I18n.t("attention_list.actions.#{label}"), routes.server_path(server, tab: tab || "overview", anchor: anchor, **params.to_h) ]
  end

  def items
    @items ||= (server_items + fleet_items).sort_by { |item| [ TONE_ORDER.fetch(item.tone), item.subject ] }
  end

  def docker_items
    @docker_items ||= (docker_server_items + [ image_vulnerabilities_item, exploited_images_item ].compact).sort_by { |item| [ TONE_ORDER.fetch(item.tone), item.subject ] }
  end

  def any? = items.any? || docker_items.any?

  def size = items.size + docker_items.size

  # Everything, Docker included, by gravity: { "crit" => [...], "warn" => [...], "info" => [...] };
  # only the `limit` most serious items when given (the overview, until "See all").
  def by_tone(limit: nil)
    all = (items + docker_items).sort_by { |item| [ TONE_ORDER.fetch(item.tone), item.subject ] }
    (limit ? all.first(limit) : all).group_by(&:tone)
  end

  # How many items of each gravity, shown or not: { "crit" => 2, "warn" => 5 }.
  def tone_counts = (items + docker_items).map(&:tone).tally

  private

  def server_items
    @servers.flat_map do |server|
      items = []
      if server.health_state == "off"
        items << Item.new("crit", :signal_slash, server.name, I18n.t("attention_list.unreachable"), I18n.t("attention_list.actions.connection"), @routes.server_path(server, tab: "overview", anchor: "server-health"), [ server_ref(server) ],
                          @since.unreachable(server))
      elsif (reasons = without_fleet_reasons(server.health_reasons, VULNERABILITY_REASONS, vulnerabilities_item || exploited_item)).any?
        first = reasons.first
        more = reasons.size > 1 ? " (+#{reasons.size - 1})" : ""
        label, path = reason_action(server, first)
        items << Item.new(first["tone"], first["tone"] == "crit" ? :x_mark : :exclamation_triangle, server.name, "#{Inventory::HealthStatus.text(first)}#{more}", label, path, [ server_ref(server) ],
                          @since.reason(server, first, :health))
      elsif server.ssh_ok == false
        items << Item.new("crit", :key, server.name, I18n.t("attention_list.key_refused"), I18n.t("attention_list.install_key"), @routes.server_path(server, tab: "overview", anchor: "server-health"), [ server_ref(server) ],
                          @since.key_refused(server))
      end
      if (orphans = @insights.orphans_by_server_id[server.id]).present?
        items << Item.new("warn", :key, server.name, I18n.t("attention_list.unknown_keys", count: orphans.size), I18n.t("attention_list.see_keys"), @routes.server_path(server, tab: "keys"), [ server_ref(server) ])
      end
      if server.inventoried_at.nil? && server.ssh_ok
        items << Item.new("info", :pulse, server.name, I18n.t("attention_list.no_inventory"), I18n.t("attention_list.actions.inventory"), @routes.server_path(server, tab: "overview"), [ server_ref(server) ],
                          server.created_at)
      end
      items
    end
  end

  def fleet_items
    [ security_updates_item, vulnerabilities_item, exploited_item, *ending_support_items, key_rotation_item ].compact
  end

  def docker_server_items
    @servers.filter_map do |server|
      next unless server.docker_status.in?(%w[warn crit])

      reasons = without_fleet_reasons(server.docker_reasons, IMAGE_VULNERABILITY_REASONS, image_vulnerabilities_item || exploited_images_item)
      next if reasons.empty?

      more = reasons.size > 1 ? " (+#{reasons.size - 1})" : ""
      Item.new(server.docker_status, :docker, server.name, "#{Inventory::HealthStatus.text(reasons.first)}#{more}", I18n.t("attention_list.see_docker"),
               @routes.server_path(server, tab: "docker"), [ server_ref(server) ], @since.reason(server, reasons.first, :docker))
    end
  end

  def security_updates_item
    return unless @summary.security_updates.positive?

    servers = @servers.select { |server| server.inventory("health")&.data&.dig("updates", "security").to_i.positive? }
    Item.new("warn", :shield_check, I18n.t("count.servers", count: servers.size), I18n.t("attention_list.security_updates", count: @summary.security_updates),
             I18n.t("attention_list.see_packages"), @routes.packages_path, servers.map { |server| server_ref(server) })
  end

  # Elio's own key is old: a leak nobody noticed stays usable as long as it
  # does. For the administrators, the only ones who can rotate it.
  def key_rotation_item
    return unless @administrator && (key = SshKey.current)&.rotation_due? && KeyRotation.in_progress.nil?

    now, since = Time.current, key.created_at
    months = (now.year * 12 + now.month) - (since.year * 12 + since.month) - (now.day < since.day ? 1 : 0)
    Item.new("info", :key, I18n.t("attention_list.elio_key"), I18n.t("attention_list.key_rotation", count: months), I18n.t("attention_list.actions.rotate_key"), @routes.settings_path(anchor: "key-rotation"))
  end

  # A release whose support ends within 6 months: to plan, a warning in the
  # last 3 (once past, it is a health reason of each server).
  def ending_support_items
    Inventory::OsReleases.of(@servers).filter_map do |release|
      next unless (months = release.months_left)

      Item.new(months > 3 ? "info" : "warn", :calendar, I18n.t("count.servers", count: release.servers.size),
               I18n.t("attention_list.support_ending", name: release.name, date: I18n.l(release.status.date, format: :long)),
               I18n.t("attention_list.see_systems"), @routes.packages_path(view: "systems"), release.servers.map { |server| server_ref(server) })
    end
  end

  # Fixable CVEs at the alert severity of each server (VulnerabilityAlert), on the whole fleet:
  # the servers' own packages (critical), their Docker images (a warning, in
  # the Docker group, when the Docker alerts ask for it).
  def vulnerabilities_item
    return @vulnerabilities_item if defined?(@vulnerabilities_item)

    @vulnerabilities_item = find_vulnerabilities_item
  end

  # On a single server, straight to its packages to update and their commands
  # (the fleet page lists the servers, the commands are on each server's page).
  def find_vulnerabilities_item
    serious_vulnerabilities_item("crit", :host, :vulnerabilities, :shield_exclamation, I18n.t("attention_list.see_vulnerabilities")) do |minimum, servers|
      if servers.one?
        [ I18n.t("attention_list.actions.fixes"), @routes.server_path(servers.first, tab: "vulnerabilities", view: "packages", fixable: 1, severity: VulnerabilityAlert.severity_for(servers.first)) ]
      else
        @routes.vulnerabilities_path(fixable: 1, severity: minimum, origin: "host")
      end
    end
  end

  def image_vulnerabilities_item
    return @image_vulnerabilities_item if defined?(@image_vulnerabilities_item)

    @image_vulnerabilities_item = find_image_vulnerabilities_item
  end

  def find_image_vulnerabilities_item
    serious_vulnerabilities_item("warn", :images, :image_vulnerabilities, :docker, I18n.t("attention_list.see_images")) do |minimum|
      @routes.vulnerabilities_path(fixable: 1, severity: minimum, origin: "image")
    end
  end

  # Fixable CVEs that CISA lists as exploited (KEV), whatever their severity:
  # an item of their own, critical, so they stand out of the serious ones.
  def exploited_item
    return @exploited_item if defined?(@exploited_item)

    @exploited_item = exploited_vulnerabilities_item(:host, :exploited, :shield_exclamation)
  end

  def exploited_images_item
    return @exploited_images_item if defined?(@exploited_images_item)

    @exploited_images_item = exploited_vulnerabilities_item(:images, :exploited_images, :docker)
  end

  def exploited_vulnerabilities_item(origin_scope, key, icon)
    scope = VulnerabilityAlert.rows(ServerVulnerability.public_send(origin_scope)).where(cve: CveRating.where(exploited: true).select(:cve))
    path = @routes.vulnerabilities_path(fixable: 1, exploited: 1, view: "cves", origin: origin_scope == :images ? "image" : "host")
    vulnerabilities_item_for(scope, "crit", icon, key, I18n.t("attention_list.see_vulnerabilities")) { path }
  end

  # The links filter on the least serious severity that alerts somewhere.
  def serious_vulnerabilities_item(tone, origin_scope, key, icon, action)
    minimum = origin_scope == :images ? VulnerabilityAlert.widest_for_images : VulnerabilityAlert.widest
    return if minimum.nil?

    scope = VulnerabilityAlert.rows(ServerVulnerability.public_send(origin_scope)).at_least(minimum)
    vulnerabilities_item_for(scope, tone, icon, key, action) { |servers| yield(minimum, servers) }
  end

  # The block gives the path of the item, or its [action, path], for these servers.
  def vulnerabilities_item_for(scope, tone, icon, key, action)
    cves = scope.distinct.count(:cve)
    return if cves.zero?

    ids = scope.distinct.pluck(:server_id)
    servers = @servers.select { |server| ids.include?(server.id) }
    action, path = Array(yield(servers)).then { |found| found.one? ? [ action, found.first ] : found }
    Item.new(tone, icon, I18n.t("count.servers", count: servers.size), I18n.t("attention_list.#{key}", count: cves), action, path, servers.map { |server| server_ref(server) })
  end

  def server_ref(server) = [ server.name, @routes.server_path(server) ]

  # The reasons of a server, without those a fleet item already shows.
  def without_fleet_reasons(reasons, keys, fleet_item)
    reasons = Array(reasons)
    fleet_item ? reasons.reject { |reason| keys.include?(reason["key"].to_s) } : reasons
  end

  # Reasons raised by the extensions, by the start of their key.
  EXTENSION_ACTIONS = { "integrations.uptime_kuma." => [ :probes, "monitors" ], "dns." => [ :dns, "dns" ],
                        "integrations.ovh.health.expiring" => [ :hosting, "ovh" ], "integrations.ovh.health.no_reverse" => [ :hosting, "ovh" ],
                        "integrations.ovh.health.reverse" => [ :hosting, "ovh" ], "integrations.ovh." => [ :ports, "firewall" ],
                        "integrations.coolify.health.dns" => [ :dns, "dns" ],
                        "integrations.coolify.health.stale_key" => [ :keys, "keys" ], "integrations.coolify." => [ :coolify, "coolify" ] }.freeze

  def reason_action(server, reason) = self.class.action_for(server, reason, @routes)
end
