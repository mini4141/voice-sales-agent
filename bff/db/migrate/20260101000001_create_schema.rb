class CreateSchema < ActiveRecord::Migration[8.1]
  def up
    enable_extension "vector"

    create_table :merchants do |t|
      t.string :name, null: false
      t.string :shop_url
      t.jsonb :persona, null: false, default: {}
      t.text :allowed_origins, array: true, null: false, default: []
      t.string :widget_key, null: false
      t.text :enc_shopify_token # Rails `encrypts`
      t.timestamps
    end
    add_index :merchants, :widget_key, unique: true
    add_index :merchants, :shop_url

    create_table :users do |t|
      t.references :merchant, null: false, foreign_key: true
      t.string :email, null: false
      t.string :password_digest, null: false
      t.timestamps
    end
    add_index :users, :email, unique: true

    # products is written by the Go scraper/recommender, so it is plain SQL (vector column + indexes).
    execute <<~SQL
      CREATE TABLE products (
        id bigserial PRIMARY KEY,
        merchant_id bigint NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
        external_id text NOT NULL,
        title text NOT NULL,
        description text NOT NULL DEFAULT '',
        price_minor bigint NOT NULL,
        currency varchar(3) NOT NULL DEFAULT 'JPY',
        category text,
        in_stock boolean NOT NULL DEFAULT true,
        url text,
        image_url text,
        embedding vector(1024),
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (merchant_id, external_id)
      );
      CREATE INDEX index_products_on_merchant_id_and_in_stock ON products (merchant_id, in_stock);
      CREATE INDEX index_products_on_embedding_hnsw ON products USING hnsw (embedding vector_cosine_ops);
    SQL

    create_table :conversations, id: :uuid do |t|
      t.references :merchant, null: false, foreign_key: true, index: false
      t.datetime :started_at, null: false, default: -> { "now()" }
      t.integer :turns, null: false, default: 0
      t.integer :recommendations_shown, null: false, default: 0
      t.integer :add_to_cart, null: false, default: 0
      t.integer :checkout_started, null: false, default: 0
      t.text :first_query
    end
    add_index :conversations, [ :merchant_id, :started_at ], name: "index_conversations_on_merchant_id_and_started_at"

    create_table :messages do |t|
      t.references :conversation, type: :uuid, null: false, foreign_key: true
      t.string :role, null: false
      t.text :content, null: false, default: ""
      t.jsonb :tool_calls
      t.datetime :at, null: false, default: -> { "now()" }
    end
  end

  def down
    drop_table :messages
    drop_table :conversations
    execute "DROP TABLE products"
    drop_table :users
    drop_table :merchants
  end
end
