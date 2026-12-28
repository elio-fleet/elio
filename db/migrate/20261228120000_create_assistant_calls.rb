# What the AI assistants read: one row per tool called on /mcp, for the
# administrators. Kept when its user or token is deleted (hence the name of
# the token as text), and purged with the journal.
class CreateAssistantCalls < ActiveRecord::Migration[8.1]
  def change
    create_table :assistant_calls do |t|
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :token_name, null: false
      t.string :ip
      t.string :tool, null: false
      t.jsonb :arguments, null: false, default: {}
      t.string :outcome, null: false
      t.integer :duration_ms, null: false
      t.integer :answer_bytes, null: false, default: 0
      t.datetime :created_at, null: false, index: true
    end
  end
end
