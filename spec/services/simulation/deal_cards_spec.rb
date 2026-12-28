require "rails_helper"

RSpec.describe Simulation::DealCards do
  let(:wallet) { "0x#{'cd' * 20}" }

  it "gives a full hand to a wallet that cannot play, and nothing to one that can" do
    described_class.call(wallet: wallet)
    cards = SimulatedNft.for_wallet(wallet)
    expect(cards.count).to eq(described_class::HAND_SIZE)

    cards.limit(7).each(&:destroy!)
    expect { described_class.call(wallet: wallet) }.not_to change(cards, :count)

    cards.first.destroy!
    expect { described_class.call(wallet: wallet) }.to change(cards, :count).from(2).to(10)
  end

  it "runs on simulated login", type: :request do
    post "/api/v1/auth/simulate", params: { wallet: wallet }, headers: sim_headers
    expect(response).to have_http_status(:ok)
    expect(SimulatedNft.for_wallet(wallet).count).to eq(10)
  end
end
