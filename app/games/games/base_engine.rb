# Interface every game engine must implement.
module Games
  class BaseEngine
    # Outcome of vetting a move: the (possibly server-normalised) payload to persist, or an error.
    # `retryable` = the failure is on our side (e.g. RPC down), not an invalid move.
    PreparedMove = Struct.new(:payload, :error, :retryable, keyword_init: true) do
      def ok? = error.nil?
    end

    attr_reader :session

    def initialize(session)
      @session = session
    end

    def valid_move?(player, move_type, payload) = raise NotImplementedError
    def all_moves_submitted?                    = raise NotImplementedError
    def resolve!                                = raise NotImplementedError  # → { winner:, loser:, draw: } (+ optional :reason, :reveal, :cpu_won)
    def cpu_moves                               = raise NotImplementedError  # → [{ move_type:, payload: }]

    # Whether a game against the CPU can be played to the end. While false, a session that
    # finds no opponent expires (Matchmaking::HandleTimeout). See "CPU vs-CPU" in docs/TECH_DEBT.md.
    def plays_vs_cpu? = false

    # Validates AND normalises a move before it is persisted. Engines that must verify
    # data against an external source (e.g. the chain) override this.
    def prepare_move(player, move_type, payload)
      if valid_move?(player, move_type, payload)
        PreparedMove.new(payload: payload)
      else
        PreparedMove.new(error: "Invalid move payload for #{move_type}")
      end
    end

    # Per-viewer game state that is safe to send to clients (never hidden information).
    def public_state(_viewer) = {}

    protected

    def player1; session.player1 end
    def player2; session.player2 end

    def moves_by(player)
      session.moves.for_player(player).ordered
    end

    def move_payload(player, move_type)
      session.moves.find_by(player_id: player.id, move_type: move_type)&.payload
    end
  end
end
