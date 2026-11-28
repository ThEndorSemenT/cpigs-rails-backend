module Cards
  # Server-side truth about a player's 3 selected cards: who owns the cards and their burn power.
  # Whatever `burn_power` the client sent is ignored — it is re-read here.
  #
  #   simulated session → simulated_nfts table (status `available`)
  #   real session      → CPigs contract: ownerOf + getBurnPower, plus hasValidGameConsent
  #                       (a missing consent would revert the whole on-chain result)
  #
  # `retryable` is true when the failure is ours (RPC down), not the player's.
  class Verifier
    Result = Struct.new(:cards, :error, :retryable, keyword_init: true) do
      def ok? = error.nil?
    end

    def self.call(session:, player:, token_ids:, chain: nil)
      new(session: session, player: player, token_ids: token_ids, chain: chain).call
    end

    def initialize(session:, player:, token_ids:, chain: nil)
      @session   = session
      @player    = player
      @token_ids = token_ids.map(&:to_s)
      @chain     = chain
    end

    def call
      return fail!("Cards must be 3 distinct token ids") unless @token_ids.uniq.size == @token_ids.size

      @session.simulation? ? verify_simulated : verify_on_chain
    rescue Blockchain::Cpigs::Error => e
      Rails.logger.error("[Cards::Verifier] #{e.class}: #{e.message}")
      fail!("Could not verify card ownership, try again", retryable: true)
    end

    private

    def verify_simulated
      owned = SimulatedNft.where(wallet_address: @player.wallet_address.downcase, collection: Simulation.collection,
                                 token_id: @token_ids, status: "available").pluck(:token_id, :burn_power).to_h
      return fail!("Card not owned or not available") unless @token_ids.all? { |id| owned.key?(id) }

      ok(@token_ids.map { |id| { "token_id" => id, "burn_power" => owned[id] } })
    end

    def verify_on_chain
      Simulation::Guard.ensure_chain_allowed!(@session)
      return fail!("Token ids must be numeric") unless @token_ids.all? { |id| id.match?(/\A\d{1,78}\z/) }

      chain  = @chain || Blockchain::Cpigs.default
      wallet = @player.wallet_address.downcase
      return fail!("Game consent missing or expired") unless chain.consent?(wallet)
      return fail!("Card not owned by player") unless @token_ids.all? { |id| chain.owner_of(id) == wallet }

      ok(@token_ids.map { |id| { "token_id" => id, "burn_power" => chain.burn_power(id) } })
    end

    def ok(cards)  = Result.new(cards: cards, error: nil, retryable: false)

    def fail!(msg, retryable: false) = Result.new(cards: nil, error: msg, retryable: retryable)
  end
end
