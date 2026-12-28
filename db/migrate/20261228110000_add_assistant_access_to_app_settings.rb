# The access of AI assistants (MCP, /mcp): off until an administrator turns it
# on, and what they may read. A category added by a later version is not in the
# saved list: it stays closed until an administrator ticks it.
class AddAssistantAccessToAppSettings < ActiveRecord::Migration[8.1]
  CATEGORIES = %w[addresses packages services docker vulnerabilities firewall ssh_access notes journal extensions].freeze

  def change
    add_column :app_settings, :assistant_enabled, :boolean, null: false, default: false
    add_column :app_settings, :assistant_categories, :jsonb, null: false, default: CATEGORIES
  end
end
