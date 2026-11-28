module Matchmaking
  class JoinGame
    # A real player without a valid on-chain game consent cannot be a loser: the whole
    # gameResult call would revert (docs/game-result-contract.md). Rejected up front.
    class ConsentRequired < StandardError
      def initialize(msg = "Game consent missing or expired: call grantGameConsent() first") = super
    end

    Result = Struct.new(:session, :matched, keyword_init: true)

    def initialize(player:, game_type:, simulation: false)
      @player     = player
      @game_type  = game_type
      @simulation = simulation
    end

    def call
      ensure_consent! unless @simulation
      session = GameSession.find_or_create_for_matchmaking(
        player: @player, game_type: @game_type, simulation: @simulation
      )

      if session.player2_id.present? || session.is_vs_cpu?
        Result.new(session: session, matched: true)
      else
        # Newly created session — schedule the timeout trigger. A re-join that returned
        # the player's existing waiting session already has one scheduled (the sweeper
        # covers it otherwise).
        if session.previously_new_record?
          Matchmaking::CpuFallbackJob.set(
            wait_until: session.expires_at
          ).perform_later(session.id)
        end
        Result.new(session: session, matched: false)
      end
    end

    private

    # Raises Blockchain::Cpigs::Error when the chain cannot be reached (controller → 503).
    def ensure_consent!
      return if Blockchain::Cpigs.default.consent?(@player.wallet_address.downcase)

      raise ConsentRequired
    end
  end
end
