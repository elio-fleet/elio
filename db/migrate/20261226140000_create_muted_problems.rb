# The problems of a server set aside by the team: "seen" until a date, or
# ignored (no date, a note says why). `subject` names the problem without what
# only measures it; `reason` is the stored reason, to show its text.
class CreateMutedProblems < ActiveRecord::Migration[8.1]
  def change
    create_table :muted_problems do |t|
      t.references :server, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :subject, null: false
      t.jsonb :reason, null: false, default: {}
      t.datetime :until
      t.text :note
      t.timestamps
      t.index [ :server_id, :subject ], unique: true
      t.index :until
    end
  end
end
