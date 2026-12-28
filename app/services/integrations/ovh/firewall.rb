# Evaluates the OVHcloud network firewall of an IP for a port, like OVH does:
# the rules in sequence order, the first one that matches decides; no
# matching rule lets the traffic through. The question is whether anyone may
# open a new connection to the port:
# - a rule for the established connections or the fragments does not decide it
#   ("permit tcp established" lets the answers in, it opens nothing);
# - a rule for some sources (address or source port) decides for them only: a
#   permit makes the port :restricted if the others are then refused, a deny
#   does not protect it from the others.
module Integrations::Ovh::Firewall
  ANY_SOURCE = [ "", "any", "0.0.0.0/0" ].freeze

  # :permit, :deny or :restricted (allowed only from some sources); nil when
  # the firewall is off; :not_covered for an IPv6 address (the OVH network
  # firewall filters only IPv4).
  def self.verdict(firewall, proto, port, ip: nil)
    return :not_covered if ip && ipv6?(ip)
    return unless firewall && firewall["enabled"]

    rules = Array(firewall["rules"]).sort_by { |rule| rule["sequence"].to_i }.select { |rule| new_connection?(rule) && matches?(rule, proto, port) }
    for_some, for_all = rules.partition { |rule| some_sources?(rule) }
    decisive = for_all.first
    return :permit unless decisive && decisive["action"] == "deny"

    for_some.any? { |rule| rule["action"] != "deny" && rule["sequence"].to_i < decisive["sequence"].to_i } ? :restricted : :deny
  end

  # Whether the rule sees the first packet of a connection (tcpOption: "established" or "syn").
  def self.new_connection?(rule) = rule["tcpOption"].to_s != "established" && rule["fragments"] != true
  private_class_method :new_connection?

  def self.some_sources?(rule) = ANY_SOURCE.exclude?(rule["source"].to_s) || rule["sourcePort"].present?
  private_class_method :some_sources?

  def self.ipv6?(ip)
    IPAddr.new(ip.to_s.split("/").first).ipv6?
  rescue IPAddr::Error
    false
  end

  def self.matches?(rule, proto, port)
    protocol = rule["protocol"].to_s
    return false unless protocol.in?([ "", "ipv4", proto.to_s ])
    return true if rule["destinationPort"].blank? || protocol.in?(%w[ipv4 icmp])

    port_matches?(rule["destinationPort"].to_s, port.to_i)
  end
  private_class_method :matches?

  # "eq 22", "range 80 443" ("80 to 443"), "gt 1024", "lt 1024", "neq 25", or a bare number.
  def self.port_matches?(expression, port)
    numbers = expression.scan(/\d+/).map(&:to_i)
    case expression
    when /\Aneq/ then numbers.first != port
    when /\Agt/ then port > numbers.first.to_i
    when /\Alt/ then port < numbers.first.to_i
    when /range|to/ then port.between?(numbers.first.to_i, numbers.last.to_i)
    else numbers.first == port
    end
  end
  private_class_method :port_matches?
end
