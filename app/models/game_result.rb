class GameResult < ApplicationRecord
  include Settleable

  OUTCOME_REASONS = %w[higher_burn_power tie most_rounds_won].freeze
  BLOCKCHAIN_STATUSES = Settleable::BLOCKCHAIN_STATUSES

  belongs_to :game_session
  belongs_to :winner, class_name: "Player", optional: true
  belongs_to :loser,  class_name: "Player", optional: true

  validates :game_session_id,   uniqueness: true
  validate  :draw_has_no_winner_or_loser

  scope :pending_blockchain, -> { where(blockchain_status: "pending") }
  scope :failed_blockchain,  -> { where(blockchain_status: "failed") }

  # Shared by HTTP responses and Action Cable (`game_resolved`); see docs/GAME_API.md.
  def result_payload
    return rounds_payload if game_session.rounds.exists?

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

  # Strength (3 rounds): per-round settlement lives on GameRound; `blockchain_status` here is the aggregate.
  def rounds_payload
    rounds  = game_session.rounds.includes(:winner, :loser).to_a
    wallets = game_session.participants.map(&:wallet_address)
    {
      type:              "game_resolved",
      session_id:        game_session.to_param,
      draw:              draw,
      reason:            outcome_reason,
      winner_wallet:     winner&.wallet_address,
      loser_wallet:      loser&.wallet_address,
      rounds_won:        wallets.index_with { |w| rounds.count { |r| r.winner&.wallet_address == w } },
      claimed:           rounds.select(&:claimed_token_id).map do |r|
        { round: r.round, token_id: r.claimed_token_id, from_wallet: r.loser&.wallet_address, to_wallet: r.winner&.wallet_address }
      end,
      blockchain_status: aggregate_blockchain_status(rounds),
      tx_hash:           nil
    }
  end

  def blockchain_payload
    { type: "blockchain_status", session_id: game_session.to_param, status: blockchain_status, tx_hash: blockchain_tx_hash }
  end

  private

  AGGREGATE_ORDER = %w[failed awaiting_stakes pending submitted notified].freeze

  # Worst state of the settlements that exist; `skipped` when nothing was claimed on-chain.
  def aggregate_blockchain_status(rounds)
    statuses = rounds.map(&:blockchain_status) - %w[skipped]
    AGGREGATE_ORDER.find { |s| statuses.include?(s) } || "skipped"
  end

  def draw_has_no_winner_or_loser
    errors.add(:draw, "cannot have a winner or loser") if draw && (winner_id || loser_id)
  end
end
