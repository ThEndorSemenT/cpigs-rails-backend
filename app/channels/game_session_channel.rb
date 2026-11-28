# Subscribe: { channel: "GameSessionChannel", session_id: "<id>" }
# On subscribe the channel transmits `session_state` (includes `state`, and `result` once resolved),
# so a reconnecting client never misses a phase. Broadcast events (full shapes: docs/GAME_API.md):
#   cards_locked      – both players locked their cards; pick phase starts (no card data: cards are face down)
#   move_received     – a player submitted a move (type only, never the payload)
#   round_resolved    – Strength: one round's outcome + the two picked cards turned face up (after every round)
#   game_resolved     – Strength: rounds won + claimed cards; Logic: outcome + reveal (+ stakes, blockchain_status)
#   blockchain_status – on-chain settlement progress (Strength: per round, with `round`)
#   expired           – matchmaking/move deadline expired (see docs/MATCHMAKING.md)
class GameSessionChannel < ApplicationCable::Channel
  def subscribed
    session = GameSession.find_by_param(params[:session_id])
    return reject if session.nil? || !session_mode_matches?(session) || !participant?(session)

    stream_from "game_session_#{session.id}"
    transmit({ type: "session_state", session: session_state(session) })
  end

  def unsubscribed = stop_all_streams

  private

  def participant?(session)
    return true unless current_player  # unauthenticated in dev
    session.player1_id == current_player.id || session.player2_id == current_player.id
  end

  def session_state(session)
    { id: session.to_param, game_type: session.game_type, status: session.status,
      is_vs_cpu: session.is_vs_cpu, player1: session.player1.wallet_address,
      player2: session.player2&.wallet_address,
      state: session.engine.public_state(current_player),
      result: session.game_result&.result_payload }
  end
end
