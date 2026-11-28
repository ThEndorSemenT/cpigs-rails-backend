module Games
  class SubmitMove
    Result = Struct.new(:move, :resolution_triggered, :error, :game_result, :retryable, keyword_init: true)

    def initialize(session:, player:, move_type:, payload:)
      @session   = session
      @player    = player
      @move_type = move_type
      @payload   = payload
    end

    def call
      rejection = precheck
      return rejection if rejection

      # Vetting may call the chain (ownership / burn power): do it outside the row lock.
      engine   = @session.engine
      prepared = engine.prepare_move(@player, @move_type, @payload)
      return error(prepared.error, retryable: prepared.retryable) unless prepared.ok?

      move = nil
      cards_just_locked = false
      restart_deadline = false
      resolve_now = false
      round_ready = false

      # Serialised per session, so two simultaneous "last moves" cannot both trigger resolution.
      @session.with_lock do
        return error("Session is not accepting moves (status: #{@session.status})") unless accepting_moves?
        return error("Move #{@move_type} already submitted by this player") if move_already_submitted?(engine)

        engine = @session.engine
        # Re-vet under the lock: gating (e.g. "both players locked their cards") may depend on the opponent's latest move.
        return error("Invalid move payload for #{@move_type}") unless engine.valid_move?(@player, @move_type, prepared.payload)

        locked_before = locked?(engine)
        move = persist_move!(prepared.payload)
        @session.start_playing! if @session.status == "active"
        cards_just_locked = !locked_before && locked?(engine)

        if engine.all_moves_submitted?
          @session.begin_resolution!
          resolve_now = true
        elsif engine.respond_to?(:round_ready?) && engine.round_ready?
          round_ready = true # multi-round games: both picked, resolve this round (the game goes on)
        end
        # Pick phase starts: round 1 gets a fresh deadline (later rounds: Games::ResolveRounds).
        restart_deadline = cards_just_locked && !@session.is_vs_cpu
        @session.update!(move_deadline_at: GameSession::MOVE_TIMEOUT_SECONDS.seconds.from_now) if restart_deadline
      end

      Games::Events.move_received(@session, @player, @move_type, resolution_triggered: resolve_now || round_ready)
      Games::Events.cards_locked(@session) if cards_just_locked
      schedule_deadline if restart_deadline
      return resolve(move) if resolve_now
      return resolve_round(move) if round_ready

      Result.new(move: move, resolution_triggered: false)
    end

    private

    def precheck
      unless accepting_moves?
        return error("Session is not accepting moves (status: #{@session.status})")
      end
      if @session.move_deadline_at && Time.current > @session.move_deadline_at
        # Deadline passed: reject the move; the session expires, or in the pick phase the late player forfeits.
        Games::MoveTimeout.new(@session).call
        return error("Move deadline passed")
      end
      error("Player is not a participant in this session") unless participant?
    end

    def resolve(move)
      # Simulated session: resolves inline so the result is returned in this response.
      # Otherwise in a job, after the lock/transaction committed, so the job always sees `resolving`.
      game_result = Games::ResolveSession.dispatch(@session)
      Result.new(move: move, resolution_triggered: true, game_result: game_result)
    end

    # A round (not the last) resolved: the game goes on, no result yet.
    def resolve_round(move)
      if @session.simulation?
        Games::ResolveRounds.new(@session).call
      else
        Games::ResolveRoundsJob.perform_later(@session.id)
      end
      Result.new(move: move, resolution_triggered: true)
    end

    def schedule_deadline
      Games::MoveDeadlineJob.set(wait_until: @session.move_deadline_at).perform_later(@session.id)
    end

    def accepting_moves? = %w[active playing].include?(@session.status)

    def locked?(engine) = engine.respond_to?(:cards_locked?) && engine.cards_locked?

    def participant?
      @session.player1_id == @player.id ||
        (@session.player2_id.present? && @session.player2_id == @player.id)
    end

    def move_already_submitted?(engine)
      return false if engine.repeatable_move?(@move_type) # validated by the engine, per round

      @session.moves.exists?(player_id: @player.id, move_type: @move_type)
    end

    def persist_move!(payload)
      next_seq = (@session.moves.maximum(:sequence) || 0) + 1
      @session.moves.create!(player: @player, move_type: @move_type, payload: payload, sequence: next_seq)
    end

    def error(message, retryable: false)
      Result.new(move: nil, resolution_triggered: false, error: message, retryable: retryable)
    end
  end
end
