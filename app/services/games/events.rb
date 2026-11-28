module Games
  # Action Cable broadcasts for a game session. A broadcast failure (e.g. Redis down)
  # must never fail the request or the resolution, so everything is rescued here.
  module Events
    module_function

    def broadcast(session, payload)
      ActionCable.server.broadcast("game_session_#{session.id}", payload)
    rescue StandardError, LoadError => e
      Rails.logger.error("[Games::Events] #{payload[:type]} for session #{session.id} failed: #{e.class}: #{e.message}")
    end

    # Moves stay hidden: only who/what type, never the payload.
    def move_received(session, player, move_type, resolution_triggered:)
      broadcast(session, type: "move_received", player_wallet: player.wallet_address,
                         move_type: move_type, resolution_triggered: resolution_triggered)
    end

    # Both players locked their cards: the pick phase starts. Cards are face down, so no card data.
    def cards_locked(session)
      broadcast(session, type: "cards_locked", session_id: session.to_param)
    end

    # One Strength round resolved (including the last one). Both picked cards are revealed.
    def round_resolved(round)
      broadcast(round.game_session, round.resolved_payload)
    end

    def game_resolved(game_result) = broadcast(game_result.game_session, game_result.result_payload)

    def blockchain_status(game_result) = broadcast(game_result.game_session, game_result.blockchain_payload)
  end
end
