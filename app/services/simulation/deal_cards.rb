module Simulation
  # Makes sure a wallet can play: with fewer than MIN_CARDS available, tops it up to HAND_SIZE.
  # Wallets that can already play are left alone, so cards won and lost still count.
  class DealCards
    MIN_CARDS = 3
    HAND_SIZE = 10

    def self.call(wallet:)
      wallet    = Simulation.normalize_wallet!(wallet)
      available = SimulatedNft.where(wallet_address: wallet, collection: Simulation.collection,
                                     status: "available").count
      return if available >= MIN_CARDS

      AssignCards.call(wallet: wallet, count: HAND_SIZE - available)
    end
  end
end
