module Simulation
  # Simulated counterpart of a round's on-chain claim: the card changes owner in `simulated_nfts`.
  #
  # Simulated ownership is one row per (wallet, token) and different wallets can hold the same token
  # (each draws from one catalog), unlike the chain. So when the new owner already holds that token the
  # card cannot be duplicated: the loser's row is removed and the winner keeps theirs (→ :merged).
  # Returns :moved, :merged or :missing (the loser no longer holds it). Idempotent.
  module TransferCard
    def self.call(from:, to:, token_id:, collection: Simulation.collection)
      from = from.to_s.downcase
      to   = to.to_s.downcase
      scope = SimulatedNft.where(wallet_address: from, collection: collection, token_id: token_id.to_s)

      SimulatedNft.transaction do
        card = scope.lock.first
        next :missing unless card

        if SimulatedNft.exists?(wallet_address: to, collection: collection, token_id: token_id.to_s)
          card.destroy!
          :merged
        else
          card.update!(wallet_address: to)
          :moved
        end
      end
    end
  end
end
