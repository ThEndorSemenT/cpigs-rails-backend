require "rails_helper"

RSpec.describe Simulation::Bot do
  include ActiveJob::TestHelper

  let(:human)  { create(:player) }
  let(:wallet) { human.wallet_address }

  def waiting(game_type: "strength", simulation: true, player1: human)
    create(:game_session, game_type: game_type, simulation: simulation, status: "waiting", player1: player1, expires_at: 1.second.ago)
  end

  %w[strength logic].each do |game_type|
    it "plays a whole #{game_type} game against a tester who is alone" do
      Simulation::DealCards.call(wallet: wallet)
      s = waiting(game_type: game_type)

      perform_enqueued_jobs { Matchmaking::CpuFallbackJob.perform_now(s.id) }
      expect(s.reload).to have_attributes(status: "playing", is_vs_cpu: false)
      expect(s.player2.wallet_address).to eq(described_class.wallet)

      cards = SimulatedNft.for_wallet(wallet).limit(3).map { |c| { "token_id" => c.token_id, "burn_power" => c.burn_power } }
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
end
