# The services about to expire (Integrations::Ovh.expiring_services).
class AddExpiresAtIndexToOvhResources < ActiveRecord::Migration[8.1]
  def change
    add_index :ovh_resources, :expires_at
  end
end
