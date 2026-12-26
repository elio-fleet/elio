# Optional key of a score provider (NVD: higher request limits), encrypted.
class AddApiKeyToScoreProviders < ActiveRecord::Migration[8.1]
  def change
    add_column :score_providers, :api_key, :text
  end
end
