# When each channel gets its daily digest (an hour of a time zone, nil: the
# instance's), and whether it is skipped when there is nothing to say.
class AddDigestScheduleToNotificationChannels < ActiveRecord::Migration[8.1]
  def change
    change_table :notification_channels, bulk: true do |t|
      t.integer :digest_hour, null: false, default: 8
      t.string :digest_time_zone
      t.boolean :digest_skip_quiet, null: false, default: false
    end
  end
end
