# The domains Coolify serves that no Uptime Kuma probe checks, to suggest
# one for each: of a server, or of the whole fleet. Domains nobody can open
# from outside (a wildcard, an IP: DomainCheck.host) are left out, and those
# of a stopped resource too.
module Integrations::Coolify::UnwatchedDomains
  Domain = Data.define(:name, :resource) do
    def url = "https://#{name}"
  end

  def self.call(server: nil)
    return [] unless Integration.enabled?(:coolify) && Integration.enabled?(:uptime_kuma)

    monitors = UptimeKumaMonitor.all.to_a
    resources = server ? server.coolify_resources.resources : CoolifyResource.resources
    resources.includes(:server).ordered.reject(&:stopped?).flat_map do |resource|
      resource.domains.filter_map { |domain| Integrations::Coolify::DomainCheck.host(domain) }.uniq
              .reject { |host| UptimeKumaMonitor.for_host(monitors, host) }.map { |host| Domain.new(name: host, resource: resource) }
    end.uniq(&:name)
  end
end
