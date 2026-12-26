# The page of a resource in the OVHcloud control panel (the manager), where
# what Elio reports can be changed: Elio itself only reads.
module Integrations::Ovh::Manager
  HOSTS = { "ovh-eu" => "https://manager.eu.ovhcloud.com", "ovh-ca" => "https://manager.ca.ovhcloud.com", "ovh-us" => "https://manager.us.ovhcloud.com" }.freeze

  def self.url(integration, resource)
    page = case resource.kind
    when "dedicated" then "dedicated/server/#{segment(resource.external_id)}"
    when "vps" then "dedicated/vps/#{segment(resource.external_id)}"
    when "instance" then "public-cloud/pci/projects/#{segment(resource.data["project"])}/instances"
    when "ip" then "dedicated/ip"
    end
    "#{HOSTS.fetch(integration.value(:endpoint).to_s, HOSTS["ovh-eu"])}/#/#{page}"
  end

  def self.segment(value) = ERB::Util.url_encode(value.to_s)
  private_class_method :segment
end
