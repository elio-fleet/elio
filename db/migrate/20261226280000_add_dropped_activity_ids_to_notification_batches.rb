class AddDroppedActivityIdsToNotificationBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :notification_batches, :dropped_activity_ids, :bigint, array: true, null: false, default: []
  end
end
