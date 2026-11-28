module Games
  # The move deadline passed. Before the pick phase (or when both players missed it) the session just
  # expires. In the pick phase, when exactly one player missed the round, they forfeit the remaining
  # rounds: the other wins them (claiming nothing — OPEN), and the game resolves as usual.
  # Idempotent; the caller has already checked that the deadline passed.
  class MoveTimeout
    def initialize(session)
      @session = session
    end

    def call
      forfeit = false
      @session.with_lock do
        return unless %w[active playing].include?(@session.status)

        engine    = @session.engine
        forfeiter = engine.respond_to?(:forfeiting_player) ? engine.forfeiting_player : nil
        if forfeiter
          @session.update!(metadata: (@session.metadata || {}).merge(
            "forfeit" => { "player_id" => forfeiter.id, "from_round" => @session.rounds.count + 1 }
          ))
          @session.begin_resolution!
          forfeit = true
        end
      end

      if forfeit
        Games::ResolveSession.dispatch(@session)
      else
        @session.expire!(reason: "move_timeout", from: %w[active playing])
      end
    end
  end
end
