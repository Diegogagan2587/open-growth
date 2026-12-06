class CreateCareerOauthTables < ActiveRecord::Migration[8.1]
  def change
    create_table :oauth_applications do |t|
      t.string :name, null: false
      t.string :uid, null: false, index: { unique: true }
      t.string :secret
      t.text :redirect_uri, null: false
      t.string :scopes, null: false, default: ""
      t.boolean :confidential, null: false, default: true
      t.timestamps
    end

    create_table :oauth_access_grants do |t|
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.references :resource_owner, null: false, foreign_key: { to_table: :account_memberships, on_delete: :cascade }
      t.string :token, null: false, index: { unique: true }
      t.integer :expires_in, null: false
      t.text :redirect_uri, null: false
      t.string :scopes, null: false
      t.string :audience, null: false
      t.string :code_challenge, null: false
      t.string :code_challenge_method, null: false
      t.datetime :created_at, null: false
      t.datetime :revoked_at
    end

    create_table :oauth_access_tokens do |t|
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.references :resource_owner, null: false, foreign_key: { to_table: :account_memberships, on_delete: :cascade }
      t.string :token, null: false, index: { unique: true }
      t.string :refresh_token, index: { unique: true }
      t.integer :expires_in, null: false
      t.string :scopes, null: false
      t.string :audience, null: false
      t.datetime :created_at, null: false
      t.datetime :revoked_at
    end
  end
end
