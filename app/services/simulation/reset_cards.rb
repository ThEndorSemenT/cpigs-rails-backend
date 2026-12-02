module Simulation
  # Deletes every simulated NFT of a wallet. Returns the number of deleted rows.
  class ResetCards
    def self.call(**kwargs) = new(**kwargs).call

    def initialize(wallet:)
      @wallet = wallet
    end

    def call
      SimulatedNft.where(wallet_address: Simulation.normalize_wallet!(@wallet)).delete_all
    end
  end
end
