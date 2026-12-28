# What is rented: the OVHcloud services and the Gandi domains, by expiry date.
class Assistant::Tools::ListHosting < Assistant::Tool
  Item = Data.define(:provider, :kind, :name, :expires_on, :renews, :server, :details)

  describe "list_hosting", "The services rented at OVHcloud (dedicated servers, VPS, instances) and the domains at Gandi: expiry date, automatic renewal, and the server each service is. " \
                           "The first to expire come first.", category: "extensions",
           properties: { server: SERVER, expires_within_days: { type: "integer", minimum: 0, maximum: 3650 }, page: PAGE }

  def self.available?(categories) = super && (Integration.enabled?(:ovh) || Integration.enabled?(:gandi))

  def answer(server: nil, expires_within_days: nil, page: 1)
    items = (Integration.enabled?(:ovh) ? ovh : []) + (Integration.enabled?(:gandi) ? gandi : [])
    if server
      server = find_server(server)
      items.select! { |item| item.server == server }
    end
    items.select! { |item| item.expires_on && item.expires_on <= expires_within_days.days.from_now.to_date } if expires_within_days
    services = paged(:services, items.sort_by { |item| [ item.expires_on || Date.new(9999), item.name.to_s ] }, page) do |item|
      shareable({ provider: item.provider, kind: item.kind, name: item.name, expires_on: item.expires_on&.iso8601, days_left: (item.expires_on - Date.current if item.expires_on)&.to_i,
                  renews_automatically: item.renews, server: item.server&.name, **item.details }.compact)
    end
    { **services, url: (link(routes.ovh_path) if Integration.enabled?(:ovh)) }
  end

  private

  def ovh
    OvhResource.services.includes(:server).map do |service|
      data = service.data
      Item.new(provider: "OVHcloud", kind: service.kind, name: service.name, expires_on: service.expires_at, renews: data["renew_automatic"], server: service.server,
               details: { offer: data["offer"], location: data["datacenter"] || data["region"], state: data["state"], addresses: (service.addresses.presence if reads?(:addresses)) })
    end
  end

  def gandi
    Integrations::Gandi.domains(Integration.find_by(kind: "gandi")).map do |domain|
      Item.new(provider: "Gandi", kind: "domain", name: domain["fqdn"], expires_on: (Time.zone.parse(domain["expires_at"]).to_date if domain["expires_at"]), renews: domain["autorenew"],
               server: nil, details: {})
    end
  end
end
