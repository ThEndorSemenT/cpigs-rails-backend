module Simulation
  # Simulated NFTs owned by a wallet, ordered for display.
  class ListCards
    def self.call(**kwargs) = new(**kwargs).call

    def initialize(wallet:)
      @wallet = wallet
    end

    def call
      SimulatedNft.where(wallet_address: Simulation.normalize_wallet!(@wallet)).order(:collection, :id)
    end
  end
end
