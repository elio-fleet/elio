# Ports kept open in IPv6 when the suggested rules block the rest of it, and
# the choice of a group (blank: that of the settings).
class AddIpv6ChoicesToFirewallRules < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :ufw_ipv6_ports, :string
    add_column :server_groups, :ufw_ipv6, :string
    add_column :server_groups, :ufw_ipv6_ports, :string
  end
end
