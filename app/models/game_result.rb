class GameResult < ApplicationRecord
  # pending         – ready to be sent on-chain (job enqueued)
  # awaiting_stakes – a winner exists but token_id_lost / token_id_to_add_power are not decided (OPEN, Games::StakeSelection)
  # submitted       – gameResult tx broadcast, waiting for the receipt
  # notified        – tx mined successfully
  # failed          – permanent failure (revert, misconfiguration, tx failed); see blockchain_tx_data
  # skipped         – never goes on-chain (draw, nil winner/loser, simulation)
  BLOCKCHAIN_STATUSES = %w[pending awaiting_stakes submitted notified failed skipped].freeze
  OUTCOME_REASONS     = %w[higher_burn_power tie].freeze

  belongs_to :game_session
  belongs_to :winner, class_name: "Player", optional: true
  belongs_to :loser,  class_name: "Player", optional: true

  validates :blockchain_status, inclusion: { in: BLOCKCHAIN_STATUSES }
  validates :game_session_id,   uniqueness: true
  validate  :draw_has_no_winner_or_loser

  scope :pending_blockchain, -> { where(blockchain_status: "pending") }
  scope :failed_blockchain,  -> { where(blockchain_status: "failed") }

  # Only a decisive game with a real winner AND loser can be settled on-chain
  # (never a draw, never a nil winner/loser, never a simulated session).
  def chain_eligible?
    !draw && winner_id.present? && loser_id.present? && !game_session.simulation?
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
    Blockchain::NotifyResultJob.perform_later(id)
  end

  # Shared by HTTP responses and Action Cable (`game_resolved`); see docs/GAME_API.md.
  def result_payload
    {
      type:                  "game_resolved",
      session_id:            game_session.to_param,
      draw:                  draw,
      reason:                outcome_reason,
      winner_wallet:         winner&.wallet_address,
      loser_wallet:          loser&.wallet_address,
      reveal:                reveal,
      token_id_lost:         token_id_lost,
      token_id_to_add_power: token_id_to_add_power,
      blockchain_status:     blockchain_status,
      tx_hash:               blockchain_tx_hash
    }
  end

  def blockchain_payload
    { type: "blockchain_status", session_id: game_session.to_param, status: blockchain_status, tx_hash: blockchain_tx_hash }
  end

  private

  def draw_has_no_winner_or_loser
    errors.add(:draw, "cannot have a winner or loser") if draw && (winner_id || loser_id)
  end
end
