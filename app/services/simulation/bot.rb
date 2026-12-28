module Simulation
  # Opponent for a tester who is alone (docs/SIMULATION.md, "Playing alone"). A normal Player with its
  # own simulated cards that plays through Games::SubmitMove, so it has no more information than a person.
  # Simulated sessions only: it never owns real NFTs nor touches the chain.
  module Bot
    DEFAULT_WALLET = "0x#{'b07'.rjust(40, '0')}".freeze

    module_function

    def wallet = ENV.fetch("BOT_WALLET_ADDRESS", DEFAULT_WALLET).downcase
    def valid_wallet? = wallet.match?(Simulation::WALLET_FORMAT)
    # Off with MATCHMAKING_CPU_FALLBACK=false, or with a BOT_WALLET_ADDRESS that is not a wallet.
    def enabled? = Matchmaking::HandleTimeout.cpu_fallback_enabled? && valid_wallet?
    def player = Player.find_or_create_by_wallet(wallet)
    def in?(session) = session.simulation? && session.player2&.wallet_address == wallet

    # Takes the empty seat of a waiting session. Returns true if it joined.
    def join(session)
      return false unless session.simulation?

      unless valid_wallet?
        Rails.logger.error("[Simulation::Bot] BOT_WALLET_ADDRESS is not a wallet address, the bot is off")
      end
      return false unless enabled? && session.player1.wallet_address != wallet

      bot = player
      DealCards.call(wallet: wallet)
      joined = session.with_lock do
        next false unless session.status == "waiting"

        session.add_second_player!(bot)
        true
      end
      play_later(session) if joined
      joined
    end

    # Never raises: the caller has already committed. A lost job is made up for by the opponent's next move;
    # without one, the move deadline expires the session.
    def play_later(session)
      BotMoveJob.perform_later(session.id)
    rescue StandardError, LoadError => e
      Rails.logger.error("[Simulation::Bot] enqueue for session #{session.id} failed: #{e.class}: #{e.message}")
    end

    # Makes every move it can now. A rejected move (e.g. the opponent has not locked their cards yet)
    # is tried again after the opponent's next move.
    def play(session)
      return unless in?(session)

      { "select_cards" => -> { { "cards" => pick_cards } }, "guess_card" => lambda {
        { "index" => rand(3) }
      } }.each do |type, payload|
        next if session.move_for(session.player2, type)

        move = Games::SubmitMove.new(session: session, player: session.player2, move_type: type,
                                     payload: payload.call).call
        break if move.error
      end
    end

    def pick_cards
      SimulatedNft.where(wallet_address: wallet, collection: Simulation.collection, status: "available")
                  .to_a.sample(3).map { |c| { "token_id" => c.token_id, "burn_power" => c.burn_power } }
    end
  end
end
