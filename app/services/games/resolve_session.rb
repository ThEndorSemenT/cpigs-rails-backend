module Games
  # Resolves a `resolving` session exactly once (row-locked, status-checked → idempotent).
  # Decides on-chain eligibility: draws and simulation (and any result without both a winner and a loser) never touch the chain;
  # a decisive human game goes on-chain once the stakes are known (Games::StakeSelection).
  class ResolveSession
    def initialize(session)
      @session = session
    end

    def call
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

      if game_result.chain_eligible?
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
      transfer_simulated_card(game_result)
      game_result
    end

    # Simulation never touches the chain, so the winner's claim is applied to `simulated_nfts` instead:
    # the winner takes the card they picked. Same transaction as the result (the caller holds the lock).
    def transfer_simulated_card(game_result)
      return unless @session.simulation? && game_result.winner && game_result.loser

      seat = (game_result.reveal || {}).values.find { |r| r.is_a?(Hash) && r["wallet"] == game_result.winner.wallet_address }
      token_id = seat&.dig("picked_card", "token_id")
      return if token_id.blank?

      Simulation::TransferCard.call(from: game_result.loser.wallet_address, to: game_result.winner.wallet_address,
                                    token_id: token_id)
    end
  end
end
