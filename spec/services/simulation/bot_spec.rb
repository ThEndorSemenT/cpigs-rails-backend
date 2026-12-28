require "rails_helper"

RSpec.describe Simulation::Bot do
  include ActiveJob::TestHelper

  let(:human)  { create(:player) }
  let(:wallet) { human.wallet_address }

  def waiting(game_type: "strength", simulation: true, player1: human)
    create(:game_session, game_type: game_type, simulation: simulation, status: "waiting", player1: player1,
                          expires_at: 1.second.ago)
  end

  def stub_env(key, default, value)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with(key, default).and_return(value)
  end

  %w[strength logic].each do |game_type|
    it "plays a whole #{game_type} game against a tester who is alone" do
      Simulation::DealCards.call(wallet: wallet)
      s = waiting(game_type: game_type)

      perform_enqueued_jobs { Matchmaking::CpuFallbackJob.perform_now(s.id) }
      expect(s.reload).to have_attributes(status: "playing", is_vs_cpu: false)
      expect(s.player2.wallet_address).to eq(described_class.wallet)

      cards = SimulatedNft.for_wallet(wallet).limit(3).map do |c|
        { "token_id" => c.token_id, "burn_power" => c.burn_power }
      end
      perform_enqueued_jobs { expect(submit_move(s, human, "select_cards", { "cards" => cards }).error).to be_nil }
      perform_enqueued_jobs { expect(submit_move(s.reload, human, "guess_card", { "index" => 0 }).error).to be_nil }

      expect(s.reload.status).to eq("resolved")
      expect(s.game_result.blockchain_status).to eq("skipped")
    end
  end

  it "never joins a real session, which expires" do
    s = waiting(simulation: false)
    Matchmaking::CpuFallbackJob.perform_now(s.id)
    expect(s.reload).to have_attributes(status: "expired", player2: nil)
  end

  it "does not play against itself" do
    s = waiting(player1: described_class.player)
    Matchmaking::CpuFallbackJob.perform_now(s.id)
    expect(s.reload).to have_attributes(status: "expired", player2: nil)
  end

  it "does not take the seat of a person who joined first" do
    other = create(:player)
    s = waiting
    s.add_second_player!(other)
    expect(described_class.join(s)).to be(false)
    expect(s.reload.player2).to eq(other)
  end

  {
    "switched off" => %w[MATCHMAKING_CPU_FALLBACK true false],
    "without a wallet set" => ["BOT_WALLET_ADDRESS", described_class::DEFAULT_WALLET, ""]
  }.each do |label, env|
    it "#{label}, leaves the usual window and lets the search expire" do
      stub_env(*env)
      s = waiting

      expect(GameSession.matchmaking_timeout_seconds(true)).to eq(GameSession::MATCHMAKING_TIMEOUT_SECONDS)
      Matchmaking::CpuFallbackJob.perform_now(s.id)
      expect(s.reload).to have_attributes(status: "expired", player2: nil)
    end
  end

  it "resolves the game with its own pick when the tester picks first" do
    ids = sim_cards_for(human)
    s = waiting
    perform_enqueued_jobs { Matchmaking::CpuFallbackJob.perform_now(s.id) }

    expect(lock_cards(s.reload, human, ids).error).to be_nil
    result = pick(s.reload, human, 0)
    expect(result).to have_attributes(error: nil, resolution_triggered: false, game_result: nil)

    perform_enqueued_jobs
    expect(s.reload.status).to eq("resolved")
  end

  it "does not fail a saved move when its job cannot be enqueued" do
    ids = sim_cards_for(human)
    s = waiting
    allow(Simulation::BotMoveJob).to receive(:perform_later).and_raise("redis down")

    expect(described_class.join(s)).to be(true)
    expect(lock_cards(s.reload, human, ids).error).to be_nil
    expect(s.moves.count).to eq(1)
  end

  it "keeps its wallet out of simulated login", type: :request do
    post "/api/v1/auth/simulate", params: { wallet: described_class.wallet }, headers: sim_headers
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
