# On-chain settlement state shared by GameResult (Logic) and GameRound (Strength, one per claimed card).
# The including model needs: game_session, winner, loser, draw, token_id_lost, token_id_to_add_power and the
# blockchain_* columns; and may override #chain_eligible_extra?.
#
#   pending         – ready to be sent on-chain (job enqueued)
#   awaiting_stakes – a winner exists but token_id_lost / token_id_to_add_power are not decided (OPEN, Games::StakeSelection)
#   submitted       – gameResult tx broadcast, waiting for the receipt
#   notified        – tx mined successfully
#   failed          – permanent failure (revert, misconfiguration, tx failed); see blockchain_tx_data
#   skipped         – never goes on-chain (draw, nil winner/loser, simulation, forfeit)
module Settleable
  extend ActiveSupport::Concern

  BLOCKCHAIN_STATUSES = %w[pending awaiting_stakes submitted notified failed skipped].freeze

  included do
    validates :blockchain_status, inclusion: { in: BLOCKCHAIN_STATUSES }
  end

  # Only a decisive game with a real winner AND loser can be settled on-chain
  # (never a draw, never a nil winner/loser, never a simulated session).
  def chain_eligible?
    !draw && winner_id.present? && loser_id.present? && !game_session.simulation? && chain_eligible_extra?
  end

  def mark_submitted!(tx_hash:, raw_tx:)
    update!(blockchain_status: "submitted", blockchain_tx_hash: tx_hash, blockchain_raw_tx: raw_tx,
            blockchain_tx_data: { tx_hash: tx_hash })
  end

  def mark_notified!(tx_data = {})
    update!(blockchain_status: "notified", blockchain_tx_data: blockchain_tx_data.to_h.merge(tx_data.stringify_keys),
            blockchain_notified_at: Time.current)
  end

  def mark_failed!(error_info = {})
    update!(blockchain_status: "failed", blockchain_tx_data: blockchain_tx_data.to_h.merge(error_info.stringify_keys))
  end

  def skip_blockchain!
    update!(blockchain_status: "skipped")
  end

  # Entry point for the (still undefined) stake choice. Validates, stores, and sends on-chain.
  def apply_stakes!(selection)
    unless Games::StakeSelection.valid?(session: game_session, winner: winner, loser: loser, selection: selection)
      raise ArgumentError, "Invalid stakes: loser must own the lost card and winner the power card"
    end

    update!(token_id_lost: selection.token_id_lost.to_s, token_id_to_add_power: selection.token_id_to_add_power.to_s,
            blockchain_status: "pending")
    enqueue_settlement
  end

  # GameResult keeps the original (id-only) job arguments; other records name their class.
  def enqueue_settlement
    if instance_of?(GameResult)
      Blockchain::NotifyResultJob.perform_later(id)
    else
      Blockchain::NotifyResultJob.perform_later(id, 0, self.class.name)
    end
  end

  private

  def chain_eligible_extra? = true
end
