# Personal access tokens: what a program (an AI assistant) sends to read Elio
# as a user. Only the SHA-256 of the token is kept, never the token.
class CreateAccessTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :access_tokens do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :digest, null: false, index: { unique: true }
      t.string :last_characters, null: false
      t.datetime :expires_at, null: false
      t.datetime :last_used_at
      t.string :last_used_ip
      t.timestamps
    end
  end
end
