# How big the activity log is, for the retention settings: its events, the
# date of the oldest one, and the disk space of the table with its indexes.
JournalSize = Data.define(:events, :oldest_at, :bytes) do
  def self.current
    new(events: Activity.count, oldest_at: Activity.minimum(:created_at),
        bytes: Activity.connection.select_value("SELECT pg_total_relation_size('activities')").to_i)
  end
end
