require "rails_helper"

RSpec.describe Simulation::TransferCard do
  let(:from) { create(:player) }
  let(:to)   { create(:player) }

  def card(player, token, power = 5)
    create(:simulated_nft, wallet_address: player.wallet_address, token_id: token, burn_power: power)
  end

  it "moves the card to the new owner" do
    card(from, "7", 13)
    expect(described_class.call(from: from.wallet_address, to: to.wallet_address, token_id: "7")).to eq(:moved)
    expect(SimulatedNft.for_wallet(to.wallet_address).pluck(:token_id, :burn_power)).to eq([["7", 13]])
    expect(SimulatedNft.for_wallet(from.wallet_address)).to be_empty
  end

  it "merges when the new owner already holds that token (simulated wallets can share tokens)" do
    card(from, "7")
    card(to, "7")
    expect(described_class.call(from: from.wallet_address, to: to.wallet_address, token_id: "7")).to eq(:merged)
    expect(SimulatedNft.for_wallet(from.wallet_address)).to be_empty
    expect(SimulatedNft.for_wallet(to.wallet_address).count).to eq(1)
  end

  it "is idempotent: a card the loser no longer holds is :missing" do
    card(from, "7")
    2.times.map { described_class.call(from: from.wallet_address, to: to.wallet_address, token_id: "7") }
         .then { |r| expect(r).to eq(%i[moved missing]) }
  end
end
