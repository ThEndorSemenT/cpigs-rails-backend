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
    expect(body.to_json).not_to include(*theirs) # opponent token_ids never leave the server before the reveal

    post_move(p1, "guess_card", { index: 2 })
    expect(JSON.parse(response.body)).to include("resolution_triggered" => false)
    post_move(p2, "guess_card", { index: 0 }) # round 1 resolves; the game goes on
    expect(JSON.parse(response.body)).to include("resolution_triggered" => true)
    expect(JSON.parse(response.body)).not_to include("result")

    mid = state_for(p1)
    expect(mid["state"]).to include("round" => 2, "my_pick" => nil, "picked_indexes" => [2])
    expect(mid["state"]["rounds"].first).to include("winner_wallet" => p1.wallet_address, "claimed_token_id" => theirs[2])
    expect(mid["state"]["rounds"].first["my_picked_card"]).to eq("token_id" => theirs[2], "burn_power" => 5)
    expect(mid.to_json).not_to include(theirs[0], theirs[1]) # still face down

    post_move(p1, "guess_card", { index: 2 }) # same index again
    expect(response).to have_http_status(:unprocessable_entity)
    expect(JSON.parse(response.body)["error"]).to match(/earlier round/)

    post_move(p1, "guess_card", { index: 1 })
    post_move(p2, "guess_card", { index: 1 })
    post_move(p1, "guess_card", { index: 0 })
    post_move(p2, "guess_card", { index: 2 })

    result = JSON.parse(response.body)["result"]
    expect(response).to have_http_status(:created)
    expect(result).to include("draw" => false, "winner_wallet" => p1.wallet_address, "loser_wallet" => p2.wallet_address,
                              "reason" => "most_rounds_won", "blockchain_status" => "skipped",
                              "rounds_won" => { p1.wallet_address => 2, p2.wallet_address => 1 })
    expect(result["claimed"].first).to eq("round" => 1, "token_id" => theirs[2],
                                          "from_wallet" => p2.wallet_address, "to_wallet" => p1.wallet_address)
    expect(state_for(p2)["result"]["winner_wallet"]).to eq(p1.wallet_address)
  end

  it "answers 503 when card verification is down (real session)" do
    real = strength_session(player1: p1, player2: p2, simulation: false)
    fake_chain.rpc_down = true
    post "/api/v1/game_sessions/#{real.to_param}/moves", params: { move_type: "select_cards", payload: cards_payload(%w[1 2 3]) },
         headers: { "Authorization" => "Bearer #{TokenService.encode(p1.wallet_address)}" }, as: :json
    expect(response).to have_http_status(:service_unavailable)
  end
end
