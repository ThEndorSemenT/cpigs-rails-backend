require "rails_helper"

RSpec.describe "Admin simulation cards", type: :request do
  let(:wallet) { "0x#{'ab' * 20}" }

  before { sign_in create(:admin_user) }

  it "renders the page" do
    get "/admin/simulation-cards"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Assign cards")
  end

  it "assigns cards to a wallet and lists them" do
    post "/admin/simulation-cards", params: { wallet: wallet, count: 4, collection: "cpigs-collection-879234287" }
    expect(response).to redirect_to("/admin/simulation-cards?wallet=#{wallet}")
    expect(flash[:notice]).to match(/Assigned 4\/4/)
    expect(SimulatedNft.where(wallet_address: wallet).count).to eq(4)

    get "/admin/simulation-cards", params: { wallet: wallet }
    expect(response.body).to include("4 card(s)")
  end

  it "rejects an invalid wallet" do
    post "/admin/simulation-cards", params: { wallet: "0x123", count: 1 }
    expect(flash[:alert]).to match(/0x \+ 40 hex/)
    expect(SimulatedNft.count).to eq(0)
  end

  it "rejects a non-positive count" do
    post "/admin/simulation-cards", params: { wallet: wallet, count: 0 }
    expect(flash[:alert]).to match(/positive/)
  end

  it "rejects an unknown collection" do
    post "/admin/simulation-cards", params: { wallet: wallet, count: 1, collection: "nope" }
    expect(flash[:alert]).to match(/Unknown collection/)
  end

  it "resets a wallet's cards" do
    create_list(:simulated_nft, 3, wallet_address: wallet)
    delete "/admin/simulation-cards", params: { wallet: wallet }
    expect(flash[:notice]).to match(/Deleted 3/)
    expect(SimulatedNft.count).to eq(0)
  end

  it "is blocked in production when simulation is not allowed", :simulation_not_allowed do
    allow(Rails.env).to receive(:production?).and_return(true)
    post "/admin/simulation-cards", params: { wallet: wallet, count: 1 }
    expect(response).to redirect_to("/admin")
    expect(SimulatedNft.count).to eq(0)
  end
end
