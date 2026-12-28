# The kinds of containers worth a filter: to watch (looping, unhealthy,
# stopped for long), root on the host (privileged or Docker socket), or with a
# port published on every interface.
module Inventory::ContainerKind
  ALL = %w[trouble host_access public].freeze

  # `container`: one of the Docker inventory (Inventory::Collectors::Docker).
  def self.match?(container, kind)
    case kind
    when "trouble" then container["looping"] || container["health"] == "unhealthy" || container["stopped_long"]
    when "host_access" then container["privileged"] || container["docker_socket"]
    when "public" then Array(container["ports"]).any? { |port| port["exposure"] == "all" }
    end.present?
  end
end
