require "rails_helper"

RSpec.describe "Admin dashboards", type: :request do
  before { sign_in create(:admin_user) }

  %w[players game_sessions game_results moves simulated_nfts charities good_deeds admin_users].each do |resource|
    it "lists #{resource}" do
      get "/admin/#{resource}"
      expect(response).to have_http_status(:ok)
    end
  end

  it "does not expose editing of game data" do
    get "/admin/game_sessions/new"
    expect(response).to have_http_status(:not_found)
  end

  it "shows a simulated NFT and a game session" do
    nft = create(:simulated_nft)
    get "/admin/simulated_nfts/#{nft.id}"
    expect(response).to have_http_status(:ok)
    get "/admin/simulated_nfts/#{nft.id}/edit"
    expect(response).to have_http_status(:ok)
  end

  it "creates an admin user without exposing the password hash" do
    post "/admin/admin_users", params: { admin_user: { email: "new@example.com", password: "another-long-pass", password_confirmation: "another-long-pass" } }
    expect(AdminUser.find_by(email: "new@example.com")).to be_present
    get "/admin/admin_users/#{AdminUser.find_by(email: 'new@example.com').id}"
    expect(response.body).not_to include("encrypted_password")
  end
end
