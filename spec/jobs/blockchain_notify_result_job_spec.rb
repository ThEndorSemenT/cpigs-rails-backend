require "rails_helper"

RSpec.describe Blockchain::NotifyResultJob do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:simulated) { false }
  let(:session)   { create(:game_session, player1: p1, player2: p2, simulation: simulated, status: "resolved") }
  let(:attrs)     { { winner: p1, loser: p2, token_id_lost: "21", token_id_to_add_power: "11" } }
  let!(:result)   { GameResult.create!({ game_session: session, blockchain_status: "pending" }.merge(attrs)) }

  def run(polls = 0) = described_class.perform_now(result.id, polls)

  context "decisive real game" do
    it "signs, persists the tx BEFORE broadcasting, and polls for the receipt" do
      fake_chain.receipt_result = nil
      run

      expect(fake_chain.built.first).to include(loser: p2.wallet_address, winner: p1.wallet_address, lost: "21", power: "11")
      expect(fake_chain.sent).to eq(["0x02f8"])
      expect(result.reload).to have_attributes(blockchain_status: "submitted", blockchain_tx_hash: "0x#{'ab' * 32}")
      expect(described_class).to have_been_enqueued.with(result.id, 1)
    end

    it "marks notified when the receipt is a success, and broadcasts the status" do
      expect { run }.to have_broadcasted_to("game_session_#{session.id}")
        .with(hash_including(type: "blockchain_status", status: "notified"))
      expect(result.reload.blockchain_status).to eq("notified")
      expect(result.blockchain_notified_at).to be_present
      expect(result.blockchain_tx_data).to include("block" => 123)
    end

    it "marks failed when the mined tx reverted" do
      fake_chain.receipt_result = { success: false, block: 9 }
      run
      expect(result.reload.blockchain_status).to eq("failed")
    end

    it "is idempotent: a retry of a submitted result re-broadcasts the SAME tx and never builds a second one" do
      fake_chain.receipt_result = nil
      run
      run(1)
      expect(fake_chain.built.size).to eq(1)
      fake_chain.receipt_result = { success: true, block: 5 }
      run(2)
      expect(fake_chain.built.size).to eq(1)
      expect(result.reload.blockchain_status).to eq("notified")
    end

    it "does nothing for results that are already notified/failed/skipped" do
      result.mark_notified!
      run
      expect(fake_chain.built).to be_empty
    end

    it "keeps the persisted tx when the broadcast fails transiently (re-broadcast on the next poll)" do
      fake_chain.broadcast_error = Blockchain::Cpigs::Error.new("timeout")
      fake_chain.receipt_result = nil
      expect { run }.not_to raise_error
      expect(result.reload).to have_attributes(blockchain_status: "submitted", blockchain_raw_tx: "0x02f8")
    end

    it "fails permanently (no retry) on a contract revert, e.g. missing consent" do
      fake_chain.build_error = Blockchain::Cpigs::Reverted.new("execution reverted: consent")
      expect { run }.not_to raise_error
      expect(result.reload.blockchain_status).to eq("failed")
      expect(result.blockchain_tx_data).to include("error" => /consent/, "class" => "Blockchain::Cpigs::Reverted")
      expect(result.blockchain_tx_hash).to be_nil
    end

    it "fails permanently when the signer is not the contract's gameAddress" do
      fake_chain.game_wallet_error = Blockchain::Cpigs::NotConfigured.new("Signer 0x1 is not the contract gameAddress 0x2")
      run
      expect(result.reload).to have_attributes(blockchain_status: "failed")
      expect(fake_chain.built).to be_empty
    end

    it "gives up with `failed` if no receipt appears after the max polls" do
      fake_chain.receipt_result = nil
      run
      run(described_class::MAX_RECEIPT_POLLS)
      expect(result.reload.blockchain_status).to eq("failed")
    end

    it "re-raises transient RPC errors so ActiveJob retries them (status stays pending)" do
      fake_chain.build_error = Blockchain::Cpigs::Error.new("rpc 502")
      expect { described_class.perform_now(result.id) }.not_to raise_error # retry_on swallows + reschedules
      expect(described_class).to have_been_enqueued.with(result.id)
      expect(result.reload.blockchain_status).to eq("pending")
    end

    context "when stakes are not decided yet (OPEN)" do
      let(:attrs) { { winner: p1, loser: p2 } }

      it "does not submit and waits as awaiting_stakes" do
        run
        expect(fake_chain.built).to be_empty
        expect(result.reload.blockchain_status).to eq("awaiting_stakes")
      end
    end
  end

  context "never submits" do
    context "a draw" do
      let(:attrs) { { draw: true } }
      it("skips") { run; expect(result.reload.blockchain_status).to eq("skipped"); expect(fake_chain.built).to be_empty }
    end

    context "a nil winner or loser" do
      let(:attrs) { { winner: p1, loser: nil, token_id_lost: "1", token_id_to_add_power: "2" } }
      it("skips") { run; expect(result.reload.blockchain_status).to eq("skipped"); expect(fake_chain.built).to be_empty }
    end


    context "a simulated session (even if the env no longer allows simulation)", :simulation_not_allowed do
      let(:simulated) { true }
      it("skips") { run; expect(result.reload.blockchain_status).to eq("skipped"); expect(fake_chain.built).to be_empty }
    end
  end

  it "does not allow a draw with a winner" do
    expect(GameResult.new(game_session: session, draw: true, winner: p1)).not_to be_valid
  end

  context "a claimed card of a Strength round (GameRound)" do
    let!(:round) do
      GameRound.create!(game_session: session, round: 1, winner: p1, loser: p2, claimed_token_id: "21", token_id_lost: "21",
                        token_id_to_add_power: "11", blockchain_status: "pending")
    end

    it "settles through the job by class name, broadcasting the round with the status" do
      fake_chain.receipt_result = nil
      expect { described_class.perform_now(round.id, 0, "GameRound") }
        .to have_broadcasted_to("game_session_#{session.id}").with(hash_including(type: "blockchain_status", round: 1, status: "submitted"))
      expect(fake_chain.built.first).to include(loser: p2.wallet_address, winner: p1.wallet_address, lost: "21")
      expect(described_class).to have_been_enqueued.with(round.id, 1, "GameRound")
    end

    it "marks notified on a successful receipt" do
      described_class.perform_now(round.id, 0, "GameRound")
      expect(round.reload.blockchain_status).to eq("notified")
    end

    it "never sends a forfeited round or a round without a claimed card" do
      round.update!(forfeited: true)
      described_class.perform_now(round.id, 0, "GameRound")
      expect(round.reload.blockchain_status).to eq("skipped")
      expect(fake_chain.built).to be_empty
    end
  end
end
