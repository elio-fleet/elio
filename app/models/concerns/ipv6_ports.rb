# The ports the suggested firewall rules keep open in IPv6 when they block
# the rest of it (AppSetting, ServerGroup): a list as the expected ports.
module Ipv6Ports
  extend ActiveSupport::Concern

  included do
    normalizes :ufw_ipv6_ports, with: ->(value) { value.squish.presence }
    validate do
      invalid = Inventory::PortList.new(ufw_ipv6_ports).invalid
      errors.add(:ufw_ipv6_ports, :invalid_ports, ports: invalid.join(", ")) if invalid.any?
    end
  end

  def ufw_ipv6_port_list = Inventory::PortList.new(ufw_ipv6_ports)
end
