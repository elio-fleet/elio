# Which categories of data a health or Docker reason tells about: a reason
# names a container, a port, a CVE or an address, which must not come out by
# the health of a server when its category is off.
module Assistant::Reasons
  PREFIXES = {
    "health.service" => %w[services], "health.units" => %w[services], "health.timer" => %w[services],
    "health.vulnerab" => %w[vulnerabilities], "health.image_vulnerab" => %w[docker vulnerabilities],
    "health.container" => %w[docker], "health.images" => %w[docker],
    "health.port" => %w[firewall], "health.package" => %w[packages],
    "integrations." => %w[extensions], "dns." => %w[extensions]
  }.freeze
  # The other reasons of Elio itself: the machine only.
  MACHINE = %w[health.key_refused health.disk health.inodes health.memory health.swap health.load health.reboot_required health.clock health.oom_kills health.unsupported].freeze
  IPV4 = /\b\d{1,3}(\.\d{1,3}){3}\b/
  IPV6 = /\h*:\h*:\h*/

  def self.categories(reason)
    key = reason["key"].to_s
    return [] if MACHINE.include?(key)

    # A reason nobody classified yet asks for everything.
    needed = PREFIXES.find { |prefix, _| key.start_with?(prefix) }&.last || Assistant::CATEGORIES
    address?(reason["params"]) ? needed | %w[addresses] : needed
  end

  def self.address?(params) = params.to_h.values.flatten.any? { |value| value.to_s.match?(IPV4) || value.to_s.match?(IPV6) }
end
