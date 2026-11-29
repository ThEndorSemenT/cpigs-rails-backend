require "rails_helper"

RSpec.describe Games::SubmitMove, "Strength" do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:simulated) { true }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: simulated) }

  context "move deadline" do
    it "rejects moves after move_deadline_at and expires the session" do
      session.update!(move_deadline_at: 1.second.ago)
      expect(lock_cards(session, p1, sim_cards_for(p1)).error).to eq("Move deadline passed")
      expect(session.reload.status).to eq("expired")
    end
  end

  context "simulated session" do
    it "rejects cards the wallet does not own, and non-available cards" do
      expect(lock_cards(session, p1, sim_cards_for(p2)).error).to match(/not owned/)
      mine = sim_cards_for(p1)
      SimulatedNft.where(token_id: mine[0]).update_all(status: "lost")
      expect(lock_cards(session, p1, mine).error).to match(/not owned or not available/)
    end

    it "ignores a tampered client burn_power and stores the server value" do
      mine = sim_cards_for(p1, [1, 2, 3])
      payload = { "cards" => mine.map { |id| { "token_id" => id, "burn_power" => 99 } } }
      expect(submit_move(session, p1, "select_cards", payload).error).to be_nil
      expect(session.move_for(p1, "select_cards").payload["cards"].map { |c| c["burn_power"] }).to eq([1, 2, 3])
    end

    it "resolves inline and returns the result without enqueuing jobs" do
      mine   = sim_cards_for(p1, [1, 2, 10])
      theirs = sim_cards_for(p2, [3, 4, 5])
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
      expect(pick(session, p1, 2).resolution_triggered).to be(false)
      res = pick(session, p2, 0)

      expect(res.resolution_triggered).to be(true)
      expect(res.game_result).to have_attributes(winner: p1, loser: p2, blockchain_status: "skipped")
      expect(session.reload.status).to eq("resolved")
      expect(Games::ResolveSessionJob).not_to have_been_enqueued
      expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
    end

    it "rejects a repeated move and a non-participant" do
      mine = sim_cards_for(p1)
      lock_cards(session, p1, mine)
      expect(lock_cards(session, p1, mine).error).to match(/already submitted/)
      outsider = create(:player)
      expect(lock_cards(session, outsider, sim_cards_for(outsider)).error).to match(/not a participant/)
    end
  end

  context "real session" do
    let(:simulated) { false }

    it "verifies ownership on-chain and reads burn power from the contract, not the client" do
      mine = chain_cards_for(p1, %w[11 12 13], powers: [4, 5, 6])
      payload = { "cards" => mine.map { |id| { "token_id" => id, "burn_power" => 99 } } }
      expect(submit_move(session, p1, "select_cards", payload).error).to be_nil
      expect(session.move_for(p1, "select_cards").payload["cards"].map { |c| c["burn_power"] }).to eq([4, 5, 6])
    end

    it "rejects cards not owned on-chain, non-numeric ids, and a player without consent" do
      chain_cards_for(p2, %w[11 12 13])
      expect(lock_cards(session, p1, %w[11 12 13]).error).to match(/not owned/)
      expect(lock_cards(session, p1, %w[a b c]).error).to match(/numeric/)
      mine = chain_cards_for(p1, %w[31 32 33])
      fake_chain.set_consent(p1.wallet_address, false)
      expect(lock_cards(session, p1, mine).error).to match(/consent/)
    end

    it "reports an RPC outage as retryable, not as an invalid move" do
      fake_chain.rpc_down = true
      res = lock_cards(session, p1, %w[11 12 13])
      expect([res.retryable, res.error]).to eq([true, "Could not verify card ownership, try again"])
    end

    it "defers resolution to the job (enqueued after commit); session stays `resolving`" do
      c1 = chain_cards_for(p1, %w[11 12 13])
      c2 = chain_cards_for(p2, %w[21 22 23])
      lock_cards(session, p1, c1)
      lock_cards(session, p2, c2)
      pick(session, p1, 0)
      res = pick(session, p2, 0)

      expect(res).to have_attributes(resolution_triggered: true, game_result: nil)
      expect(session.reload.status).to eq("resolving")
      expect(Games::ResolveSessionJob).to have_been_enqueued.with(session.id)
    end
  end

  context "events" do
    it "broadcasts move_received (no payload) and cards_locked (no card data)" do
      mine = sim_cards_for(p1)
      theirs = sim_cards_for(p2)
      expect { lock_cards(session, p1, mine) }
        .to have_broadcasted_to("game_session_#{session.id}").with(hash_including(type: "move_received", move_type: "select_cards"))
      expect { lock_cards(session, p2, theirs) }
        .to have_broadcasted_to("game_session_#{session.id}").with(type: "cards_locked", session_id: session.to_param)

      msgs = []
      allow(ActionCable.server).to receive(:broadcast) { |_c, m| msgs << m }
      pick(session, p1, 1)
      expect(msgs.map { |m| m[:type] }).to eq(["move_received"])
      expect(msgs.first.keys).not_to include(:payload, :index)
    end
  end
end
