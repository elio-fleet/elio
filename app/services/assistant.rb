# What an AI assistant reads in Elio through the Model Context Protocol
# (McpController, /mcp): only what is already in the database, never a write
# nor a connection to a server. Off until an administrator turns it on, with
# the categories of data it may read (Settings → AI assistant).
module Assistant
  # Besides the servers themselves (name, groups, system, health), always readable.
  CATEGORIES = %w[addresses packages services docker vulnerabilities firewall ssh_access notes journal extensions].freeze

  def self.enabled? = AppSetting.current.assistant_enabled?

  def self.category_label(category) = I18n.t("assistant.categories.#{category}.label")

  def self.category_hint(category) = I18n.t("assistant.categories.#{category}.hint")
end
