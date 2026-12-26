# Hides the setup steps of the overview, for good.
class AddOnboardingHiddenAtToAppSettings < ActiveRecord::Migration[8.1]
  def up
    add_column :app_settings, :onboarding_hidden_at, :datetime
    # An installation already in use does not see its setup steps come back.
    execute "UPDATE app_settings SET onboarding_hidden_at = CURRENT_TIMESTAMP WHERE EXISTS (SELECT 1 FROM servers WHERE inventoried_at IS NOT NULL)"
  end

  def down
    remove_column :app_settings, :onboarding_hidden_at
  end
end
