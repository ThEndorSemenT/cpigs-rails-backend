# One resolved round of a Strength game (see Games::StrengthEngine, docs/GAME_API.md).
# The winner claims the card they picked (`claimed_token_id`, the loser's card); that claim is settled
# on-chain by its own `gameResult` tx, so the settlement state lives here.
class GameRound < ApplicationRecord
  include Settleable

  belongs_to :game_session
  belongs_to :winner, class_name: "Player", optional: true
  belongs_to :loser,  class_name: "Player", optional: true

  validates :round, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :game_session_id }
  validate  :draw_has_no_winner_or_loser

  # `round_resolved` event (Action Cable) — see docs/GAME_API.md. `score` is the tally up to this round.
  def resolved_payload
    played = game_session.rounds.select { |r| r.round <= round }
    {
      type:              "round_resolved",
      session_id:        game_session.to_param,
      round:             round,
      draw:              draw,
      forfeited:         forfeited,
      winner_wallet:     winner&.wallet_address,
      reveal:            reveal,
      claimed_token_id:  claimed_token_id,
      score:             { player1: played.count { |r| r.winner_id == game_session.player1_id },
                           player2: played.count { |r| r.winner_id && r.winner_id == game_session.player2_id } }
    }
  end

  def blockchain_payload
    { type: "blockchain_status", session_id: game_session.to_param, round: round,
      status: blockchain_status, tx_hash: blockchain_tx_hash }
  end

  private

  # A draw claims nothing; a forfeited round has no picked card (OPEN: forfeits claim nothing).
  def chain_eligible_extra? = claimed_token_id.present? && !forfeited

  def draw_has_no_winner_or_loser
    errors.add(:draw, "cannot have a winner or loser") if draw && (winner_id || loser_id)
  end
end
