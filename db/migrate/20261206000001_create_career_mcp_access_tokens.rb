class CreateCareerMcpAccessTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :career_mcp_access_tokens do |t|
      t.references :account_membership, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :token_digest, null: false
      t.string :token_prefix, null: false
      t.string :scopes, null: false
      t.string :audience, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :career_mcp_access_tokens, :token_digest, unique: true
  end
end
