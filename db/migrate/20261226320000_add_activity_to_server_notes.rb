# A note may explain an event of the journal.
class AddActivityToServerNotes < ActiveRecord::Migration[8.1]
  def change
    # The event a note explains; the note outlives it (retention of the journal), with its text.
    add_reference :server_notes, :activity, foreign_key: { on_delete: :nullify }
    add_column :server_notes, :about, :text
  end
end
