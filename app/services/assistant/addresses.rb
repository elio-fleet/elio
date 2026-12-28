# Hides the IP addresses of a text when the category "addresses" is off.
# "Everywhere" and the machine itself (0.0.0.0, ::, 127.0.0.1, ::1) stay: they
# tell how a port is exposed, not where the server is.
module Assistant::Addresses
  HIDDEN = "[address hidden]".freeze
  CANDIDATE = /(?<![\w.:])(?:\d{1,3}(?:\.\d{1,3}){3}|\h{0,4}:[\h:]{0,40}:[\h:.]{0,40})(?![\w:])/

  def self.hide(text)
    text.gsub(CANDIDATE) do |candidate|
      # The dot that ends a sentence is not part of the address.
      address = candidate.delete_suffix(".")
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
