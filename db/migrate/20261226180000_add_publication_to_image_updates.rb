# What the new version of an image says of itself: when it was built, where
# its sources are; `details_for` is the version these were read from.
class AddPublicationToImageUpdates < ActiveRecord::Migration[8.1]
  def change
    add_column :image_updates, :published_at, :datetime
    add_column :image_updates, :source_url, :string
    add_column :image_updates, :details_for, :string
  end
end
