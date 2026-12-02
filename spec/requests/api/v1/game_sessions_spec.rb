require "rails_helper"

RSpec.describe "Api::V1::GameSessions (strength game)", type: :request do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: true) }
  let!(:mine)   { sim_cards_for(p1, [1, 2, 10]) }
  let!(:theirs) { sim_cards_for(p2, [3, 4, 5]) }

  def headers_for(player) = sim_headers("Authorization" => "Bearer #{TokenService.encode(player.wallet_address, sim: true)}")

  def post_move(player, type, payload)
    post "/api/v1/game_sessions/#{session.to_param}/moves", params: { move_type: type, payload: payload }, headers: headers_for(player), as: :json
  end

  def state_for(player)
    get "/api/v1/game_sessions/#{session.to_param}", headers: headers_for(player)
    JSON.parse(response.body)
  end

  it "plays a full game over HTTP; the opponent's cards stay hidden until the reveal" do
    post_move(p1, "select_cards", cards_payload(mine))
    expect(response).to have_http_status(:created)

    post_move(p1, "guess_card", { index: 0 }) # too early
    expect(response).to have_http_status(:unprocessable_entity)

    post_move(p2, "select_cards", cards_payload(theirs))
    body = state_for(p1)
    expect(body["state"]).to include("cards_locked" => true, "my_pick" => nil)
    expect(body["state"]["my_cards"].map { |c| c["token_id"] }).to eq(mine)
    expect(body["result"]).to be_nil
    # opponent token_ids never leave the server before the reveal (matched as quoted JSON strings,
    # so a timestamp such as "2026-12-02" cannot match the token id "2-0")
    expect(body.to_json).not_to include(*theirs.map { |id| %("#{id}") })

    post_move(p1, "guess_card", { index: 2 })
    expect(JSON.parse(response.body)).to include("resolution_triggered" => false)
    post_move(p2, "guess_card", { index: 0 })

    result = JSON.parse(response.body)["result"]
    expect(response).to have_http_status(:created)
    expect(result).to include("draw" => false, "winner_wallet" => p2.wallet_address, "loser_wallet" => p1.wallet_address,
                              "reason" => "higher_burn_power", "blockchain_status" => "skipped")
    expect(result["reveal"]["player1"]["picked_card"]).to eq("token_id" => theirs[2], "burn_power" => 5)
    expect(state_for(p2)["result"]["winner_wallet"]).to eq(p2.wallet_address)
  end

  it "answers 503 when card verification is down (real session)" do
    real = strength_session(player1: p1, player2: p2, simulation: false)
    fake_chain.rpc_down = true
    post "/api/v1/game_sessions/#{real.to_param}/moves", params: { move_type: "select_cards", payload: cards_payload(%w[1 2 3]) },
         headers: { "Authorization" => "Bearer #{TokenService.encode(p1.wallet_address)}" }, as: :json
    expect(response).to have_http_status(:service_unavailable)
  end
end
