module Games
  # Records every round that can be resolved (both players picked, or the rest of a forfeited game),
  # exactly once: row-locked, and (session, round) is unique → idempotent. After commit it broadcasts
  # `round_resolved`, queues the claimed card's on-chain settlement, and restarts the move deadline for
  # the next round. Called inline for simulated sessions, from Games::ResolveRoundsJob otherwise, and
  # first thing by Games::ResolveSession for the last round.
  class ResolveRounds
    def initialize(session)
      @session = session
    end

    # → the GameRounds created by this call.
    def call
      created = []
      next_deadline = nil

      @session.with_lock do
        return [] unless %w[active playing resolving].include?(@session.status)

        @session.engine.resolvable_rounds.each { |outcome| created << record!(outcome) }
        if created.any? && @session.status != "resolving" && @session.rounds.count < Games::StrengthEngine::ROUNDS_TOTAL
          # Per-round deadline: both players have MOVE_TIMEOUT_SECONDS for the next pick.
          @session.update!(move_deadline_at: GameSession::MOVE_TIMEOUT_SECONDS.seconds.from_now)
          next_deadline = @session.move_deadline_at
        end
      end

      # After commit, so jobs and clients never observe uncommitted state.
      created.each do |round|
        Games::Events.round_resolved(round)
        round.enqueue_settlement if round.blockchain_status == "pending"
      end
      Games::MoveDeadlineJob.set(wait_until: next_deadline).perform_later(@session.id) if next_deadline
      created
    end

    private

    def record!(outcome)
      round = @session.rounds.new(
        round: outcome[:round], winner: outcome[:winner], loser: outcome[:loser], draw: outcome[:draw],
        forfeited: outcome[:forfeited], outcome_reason: outcome[:reason],
        claimed_token_id: outcome[:claimed_token_id], reveal: outcome[:reveal], blockchain_status: "skipped"
      )
      assign_settlement(round) if round.chain_eligible?
      round.save!
      transfer_simulated_card(round)
      round
    end

    # Simulation never touches the chain, so the claim is applied to `simulated_nfts` instead. Same
    # transaction as the round: the round and the ownership change are recorded together.
    def transfer_simulated_card(round)
      return unless @session.simulation? && round.claimed_token_id.present? && round.winner && round.loser

      Simulation::TransferCard.call(from: round.loser.wallet_address, to: round.winner.wallet_address,
                                    token_id: round.claimed_token_id)
    end

    # The claimed card is `token_id_lost`; which card gets the +2 power is OPEN (Games::StakeSelection).
    def assign_settlement(round)
      selection = Games::StakeSelection.call(session: @session, winner: round.winner, loser: round.loser,
                                             claimed_token_id: round.claimed_token_id)
      if selection && Games::StakeSelection.valid?(session: @session, winner: round.winner, loser: round.loser, selection: selection)
        round.token_id_lost         = selection.token_id_lost.to_s
        round.token_id_to_add_power = selection.token_id_to_add_power.to_s
        round.blockchain_status     = "pending"
      else
        round.blockchain_status = "awaiting_stakes"
      end
    end
  end
end
