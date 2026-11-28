# Logic game result details + on-chain submission state.
#   outcome_reason        – exact_guess | none_correct | both_correct (see Games::LogicEngine)
#   reveal                – both orders/guesses, shown to clients once the game is resolved
#   token_id_lost / _power – OPEN product item: how they are chosen is not defined yet
#                           (Games::StakeSelection). uint256 → stored as strings.
#   blockchain_tx_hash / blockchain_raw_tx – the signed gameResult tx is persisted BEFORE it is
#                           broadcast, so retries re-broadcast the same tx instead of sending a second one.
class AddLogicResultFieldsToGameResults < ActiveRecord::Migration[8.1]
  def change
    add_column :game_results, :outcome_reason,        :string
    add_column :game_results, :reveal,                :jsonb, null: false, default: {}
    add_column :game_results, :token_id_lost,         :string
    add_column :game_results, :token_id_to_add_power, :string
    add_column :game_results, :blockchain_tx_hash,    :string
    add_column :game_results, :blockchain_raw_tx,     :text
    add_index  :game_results, :blockchain_tx_hash
  end
end
