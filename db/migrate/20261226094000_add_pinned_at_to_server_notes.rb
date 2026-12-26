# A note can be pinned at the top of its server's page (a procedure, a
# warning): the time it was pinned, nil when it is not. The partial index
# serves the pinned notes of a server, read on every page of that server.
class AddPinnedAtToServerNotes < ActiveRecord::Migration[8.1]
  def change
    add_column :server_notes, :pinned_at, :datetime
    add_index :server_notes, [ :server_id, :pinned_at ], where: "pinned_at IS NOT NULL", name: "index_server_notes_pinned"
  end
end
