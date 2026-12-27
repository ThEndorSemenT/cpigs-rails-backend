module Simulation
  # Opponent for a tester who is alone (docs/SIMULATION.md, "Bot player"). A normal Player with its
  # own simulated cards that plays through Games::SubmitMove, so it has no more information than a person.
  # Simulated sessions only: it never owns real NFTs nor touches the chain.
  module Bot
    DEFAULT_WALLET = "0x#{'b07'.rjust(40, '0')}".freeze

    module_function

    def wallet = (ENV["BOT_WALLET_ADDRESS"].presence || DEFAULT_WALLET).downcase
    def player = Player.find_or_create_by_wallet(wallet)
    def in?(session) = session.simulation? && session.player2&.wallet_address == wallet

    # Takes the empty seat of a waiting session. Returns true if it joined.
    def join(session)
      return false unless session.simulation? && session.player1.wallet_address != wallet

      bot = player
      DealCards.call(wallet: wallet)
      joined = session.with_lock do
        next false unless session.status == "waiting"

        session.add_second_player!(bot)
        true
      end
      BotMoveJob.perform_later(session.id) if joined
      joined
    end

    # Makes every move it can now. A rejected move (e.g. the opponent has not locked their cards yet)
    # is tried again after the opponent's next move.
    def play(session)
      return unless in?(session)

      { "select_cards" => -> { { "cards" => pick_cards } }, "guess_card" => -> { { "index" => rand(3) } } }.each do |type, payload|
        next if session.move_for(session.player2, type)

        move = Games::SubmitMove.new(session: session, player: session.player2, move_type: type, payload: payload.call).call
        break if move.error
      end
    end

    def pick_cards
      SimulatedNft.where(wallet_address: wallet, collection: Simulation.collection, status: "available")
                  .to_a.sample(3).map { |c| { "token_id" => c.token_id, "burn_power" => c.burn_power } }
    end
  end
end
