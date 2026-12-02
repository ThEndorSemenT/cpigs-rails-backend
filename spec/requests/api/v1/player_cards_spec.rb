require "rails_helper"

RSpec.describe "GET /api/v1/players/:wallet/cards", type: :request do
  let(:wallet) { "0x#{'ab' * 20}" }
  let(:path)   { "/api/v1/players/#{wallet}/cards" }

  it "returns the wallet's cards for a simulated request" do
    nft = create(:simulated_nft, wallet_address: wallet, token_id: "7", name: "Pig 7", burn_power: 9)
    create(:simulated_nft) # other wallet
    NftThumbnail.create!(collection: "cpigs-collection-879234287", token_id: "7", image_url: "https://img.test/7.png")
    get path, headers: sim_headers

    expect(response).to have_http_status(:ok)
    body = JSON.parse(response.body)
    expect(body).to include("wallet" => wallet, "collection" => "cpigs-collection-879234287")
    expect(body["cards"]).to eq([{ "id" => nft.id, "token_id" => "7", "name" => "Pig 7",
                                    "thumb_url" => "https://img.test/7.png?w=200", "burn_power" => 9, "status" => "available" }])
  end

  it "builds the thumbnail at the requested width and is nil for tokens not yet minted" do
    create(:simulated_nft, wallet_address: wallet, token_id: "7")
    create(:simulated_nft, wallet_address: wallet, token_id: "8")
    NftThumbnail.create!(collection: "cpigs-collection-879234287", token_id: "7", image_url: "https://img.test/7.png")
    get "#{path}?thumb_width=500", headers: sim_headers

    cards = JSON.parse(response.body)["cards"].index_by { |c| c["token_id"] }
    expect(cards["7"]["thumb_url"]).to eq("https://img.test/7.png?w=500")
    expect(cards["8"]["thumb_url"]).to be_nil
  end

  it "rejects a malformed wallet" do
    get "/api/v1/players/0x123/cards", headers: sim_headers
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "is 404 without the simulation header (real mode unchanged)" do
    create(:simulated_nft, wallet_address: wallet)
    get path
    expect(response).to have_http_status(:not_found)
  end

  it "is an explicit 403 when the header is sent but simulation is not allowed", :simulation_not_allowed do
    get path, headers: sim_headers
    expect(response).to have_http_status(:forbidden)
  end
end
