# What no probe of Uptime Kuma watches: servers, and domains that lead to the fleet.
class Assistant::Tools::ListUnmonitored < Assistant::Tool
  describe "list_unmonitored", "What no Uptime Kuma probe watches: the servers without a probe, and the domains (DNS records that lead to a server, domains of the Coolify applications) that no probe checks by name. " \
                               "Not every domain needs a probe.", category: "extensions", properties: { page: PAGE.merge(description: "Page of the domains, from 1.") }

  def self.available?(categories) = super && Integration.enabled?(:uptime_kuma)

  def answer(page: 1)
    without = Server.where.not(id: UptimeKumaMonitor.attached.select(:server_id)).order(:name).to_a
    { servers_without_probe_total: without.size, **named(:servers_without_probe, without, PER_PAGE), **(reads?(:addresses) ? { domains_without_probe: domains(page) } : { domains: "not shared" }),
      synchronized_at: time(Integration.find_by(kind: "uptime_kuma")&.last_synced_at), url: link(routes.monitors_path(filter: "without")) }
  end

  private

  def domains(page)
    watched = UptimeKumaMonitor.all.flat_map { |monitor| [ monitor.hostname, monitor.url_host ] }.compact.to_set(&:downcase)
    found = (from_dns + from_coolify).group_by(&:first).except(*watched).sort
    paged(:results, found, page) do |name, entries|
      { domain: name, servers: entries.filter_map(&:second).uniq, application: entries.filter_map(&:third).first, known_from: entries.map(&:last).uniq }.compact
    end
  end

  # [[name, server, application, source]]; a wildcard is not a name to check.
  def from_dns
    return [] unless Dns.enabled?

    DnsRecord.attached.where(disabled: false).where.not("dns_records.name LIKE '*%'").includes(:server).map { |record| [ record.name.downcase, record.server.name, nil, record.source_label ] }
  end

  def from_coolify
    return [] unless Integration.enabled?(:coolify)

    CoolifyResource.resources.includes(:server).flat_map do |resource|
      resource.domains.filter_map { |domain| Integrations::Coolify::DomainCheck.host(domain) }.uniq.map { |host| [ host.downcase, resource.server&.name, resource.name, "Coolify" ] }
    end
  end
end
