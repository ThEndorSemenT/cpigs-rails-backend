require "rails_helper"

RSpec.describe "Simulation::ListCards / Simulation::ResetCards" do
  let(:wallet) { "0x#{'AB' * 20}" }
  let(:other)  { "0x#{'cd' * 20}" }

  before do
    create_list(:simulated_nft, 2, wallet_address: wallet.downcase)
    create(:simulated_nft, wallet_address: other)
  end

  it "lists only the (case-insensitive) wallet's cards" do
    expect(Simulation::ListCards.call(wallet: wallet).count).to eq(2)
  end

  it "resets only the wallet's cards and returns the count" do
    expect(Simulation::ResetCards.call(wallet: wallet)).to eq(2)
    expect(SimulatedNft.pluck(:wallet_address)).to eq([other])
  end

  it "rejects invalid wallets" do
    expect { Simulation::ListCards.call(wallet: "0x123") }.to raise_error(ArgumentError, /0x \+ 40 hex/)
    expect { Simulation::ResetCards.call(wallet: nil) }.to raise_error(ArgumentError, /0x \+ 40 hex/)
  end
end
