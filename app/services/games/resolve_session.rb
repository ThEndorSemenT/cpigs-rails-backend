module Games
  # Resolves a `resolving` session exactly once (row-locked, status-checked → idempotent).
  # Decides on-chain eligibility: draws and simulation (and any result without both a winner and a loser) never touch the chain;
  # a decisive human game goes on-chain once the stakes are known (Games::StakeSelection).
  class ResolveSession
    # Resolves now (simulated sessions: the response carries the result) or in a job (real sessions).
    # → the GameResult for simulated sessions, nil otherwise.
    def self.dispatch(session)
      if session.simulation?
        new(session).call
      else
        Games::ResolveSessionJob.perform_later(session.id)
        nil
      end
    end

    def initialize(session)
      @session = session
    end

    def call
      # Multi-round games: record the rounds still open (e.g. the last one) before the game result.
      Games::ResolveRounds.new(@session).call if @session.status == "resolving" && @session.engine.respond_to?(:resolvable_rounds)
      game_result = nil
      created = false

      @session.with_lock do
        if @session.status == "resolving"
          game_result = resolve_and_record!
          created = true
        else
          game_result = @session.game_result
        end
      end
      return game_result unless created

      # After commit, so jobs and clients never observe uncommitted state.
      Games::Events.game_resolved(game_result)
      Blockchain::NotifyResultJob.perform_later(game_result.id) if game_result.blockchain_status == "pending"
      game_result
    end

    private

    def resolve_and_record!
      result = @session.engine.resolve!
      draw   = result[:draw] ? true : false
      winner = draw ? nil : result[:winner]
      loser  = draw ? nil : result[:loser]

      @session.resolve!(winner_player: winner, draw: draw)
      game_result = GameResult.new(
        game_session: @session, winner: winner, loser: loser, draw: draw,
        outcome_reason: result[:reason], reveal: result[:reveal] || {}, blockchain_status: "pending"
      )

      if @session.engine.respond_to?(:settles_per_round?) && @session.engine.settles_per_round?
        # Settled per claimed card (GameRound), see Games::ResolveRounds.
        game_result.blockchain_status = "skipped"
      elsif game_result.chain_eligible?
        selection = Games::StakeSelection.call(session: @session, winner: winner, loser: loser)
        if selection && Games::StakeSelection.valid?(session: @session, winner: winner, loser: loser, selection: selection)
          game_result.token_id_lost         = selection.token_id_lost.to_s
          game_result.token_id_to_add_power = selection.token_id_to_add_power.to_s
        else
          game_result.blockchain_status = "awaiting_stakes"
        end
      else
        game_result.blockchain_status = "skipped"
      end
      game_result.save!
      game_result
    end
  end
end
