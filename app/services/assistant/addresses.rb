# Hides the IP addresses of a text when the category "addresses" is off.
# "Everywhere" and the machine itself (0.0.0.0, ::, 127.0.0.1, ::1) stay: they
# tell how a port is exposed, not where the server is.
module Assistant::Addresses
  HIDDEN = "[address hidden]".freeze
  # The IPv6 form first: "::ffff:192.0.2.1" is one address. An IPv4 may touch a colon ("192.0.2.1:22", "from:192.0.2.1").
  CANDIDATE = /(?<![\w.:])\h{0,4}:[\h:]{0,40}:[\h:.]{0,40}(?![\w:])|(?<![\w.])\d{1,3}(?:\.\d{1,3}){3}(?!\w|\.\d)/

  def self.hide(text)
    text.gsub(CANDIDATE) do |candidate|
      # Neither the dot that ends a sentence nor the colon before a message is part of the address.
      address = candidate.delete_suffix(".").sub(/(?<!:):\z/, "")
      private_to_the_fleet?(address) ? candidate.sub(address, HIDDEN) : candidate
    end
  end

  def self.hide_all(value) = Assistant::Texts.map(value) { |text| hide(text) }

  def self.private_to_the_fleet?(text)
    address = IPAddr.new(text)
    !address.loopback? && address.to_i != 0
  rescue IPAddr::Error
    false
  end
  private_class_method :private_to_the_fleet?
end
