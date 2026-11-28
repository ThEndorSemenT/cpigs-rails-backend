# One row per resolved Strength round. Holds the round outcome and its own on-chain settlement
# (the claimed card is sent through `gameResult`, one tx per claimed card — see Blockchain::NotifyResultJob).
class CreateGameRounds < ActiveRecord::Migration[8.1]
  def change
    create_table :game_rounds do |t|
      t.references :game_session, null: false, foreign_key: true
      t.integer :round, null: false
      t.references :winner, foreign_key: { to_table: :players }
      t.references :loser,  foreign_key: { to_table: :players }
      t.boolean :draw,      null: false, default: false
      t.boolean :forfeited, null: false, default: false
      t.string  :outcome_reason
      t.string  :claimed_token_id
      t.jsonb   :reveal, null: false, default: {}
      t.string  :token_id_lost
      t.string  :token_id_to_add_power
      t.string  :blockchain_status, null: false, default: "skipped"
      t.string  :blockchain_tx_hash
      t.text    :blockchain_raw_tx
      t.jsonb   :blockchain_tx_data, default: {}
      t.datetime :blockchain_notified_at
      t.timestamps
    end
    add_index :game_rounds, %i[game_session_id round], unique: true
    add_index :game_rounds, :blockchain_status
    add_index :game_rounds, :blockchain_tx_hash
  end
end
