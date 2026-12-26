# The events of a grouped notification that were over before it left: not sent, but kept for the journal.
class AddDroppedActivityIdsToNotificationBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :notification_batches, :dropped_activity_ids, :bigint, array: true, null: false, default: []
  end
end
