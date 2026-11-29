require "rails_helper"

RSpec.describe GameSessionChannel, type: :channel do
  let(:player)       { create(:player) }
  let(:real_session) { create(:game_session, player1: player) }
  let(:sim_session)  { create(:game_session, player1: player, simulation: true) }

  it "matches connection mode and session mode" do
    stub_connection(current_player: player, simulation: true)
    subscribe(session_id: sim_session.to_param)
    expect(subscription).to be_confirmed
    subscribe(session_id: real_session.to_param)
    expect(subscription).to be_rejected
  end

  it "rejects a real connection on a simulated session" do
    stub_connection(current_player: player, simulation: false)
    subscribe(session_id: sim_session.to_param)
    expect(subscription).to be_rejected
  end
end

RSpec.describe GameSessionChannel, "game state", type: :channel do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: true) }
  let!(:mine)   { sim_cards_for(p1, [1, 2, 10]) }
  let!(:theirs) { sim_cards_for(p2, [3, 4, 5]) }

  it "replays the phase on (re)subscribe without leaking the opponent's face-down cards" do
    lock_cards(session, p1, mine)
    lock_cards(session, p2, theirs)
    stub_connection(current_player: p1, simulation: true)
    subscribe(session_id: session.to_param)

    state = transmissions.last["session"]["state"]
    expect(state).to include("cards_locked" => true)
    expect(state["my_cards"].map { |c| c["token_id"] }).to eq(mine)
    expect(transmissions.last.to_json).not_to include(*theirs)
  end

  it "replays the result (with the two revealed cards) after resolution" do
    lock_cards(session, p1, mine)
    lock_cards(session, p2, theirs)
    pick(session, p1, 2)
    pick(session, p2, 0)
    stub_connection(current_player: p2, simulation: true)
    subscribe(session_id: session.to_param)

    result = transmissions.last["session"]["result"]
    expect(result).to include("type" => "game_resolved", "winner_wallet" => p2.wallet_address)
    expect(result["reveal"]["player1"]["picked_card"]["burn_power"]).to eq(5)
  end
end
