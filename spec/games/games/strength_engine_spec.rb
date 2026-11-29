require "rails_helper"

RSpec.describe Games::StrengthEngine do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: true) }
  let!(:mine)   { sim_cards_for(p1, [1, 2, 10]) }
  let!(:theirs) { sim_cards_for(p2, [3, 4, 5]) }

  # p1 picks `i1` of p2's cards, p2 picks `i2` of p1's cards.
  def play(i1, i2)
    lock_cards(session, p1, mine)
    lock_cards(session, p2, theirs)
    pick(session, p1, i1)
    pick(session, p2, i2)
    session.reload.game_result
  end

  describe "comparison: the owner of the higher picked card wins" do
    it "player2 wins when their card (picked by p1) is stronger" do
      r = play(2, 0) # p1 picked p2's 5, p2 picked p1's 1
      expect([r.winner, r.loser, r.draw, r.outcome_reason]).to eq([p2, p1, false, "higher_burn_power"])
    end

    it "player1 wins when their card (picked by p2) is stronger" do
      r = play(0, 2) # p1 picked p2's 3, p2 picked p1's 10
      expect([r.winner, r.loser, r.draw]).to eq([p1, p2, false])
    end

    # OPEN(product): equal Burn Power is not defined in the manual. Draw until confirmed (#judge).
    it "is a draw on equal Burn Power: no winner/loser, nothing on-chain" do
      p2_cards = sim_cards_for(create(:player), [1, 2, 3]) # unused; keep p2's hand distinct below
      SimulatedNft.where(token_id: theirs[2]).update_all(burn_power: 10) # p2's index 2 now ties with p1's index 2
      r = play(2, 2)
      expect([r.winner, r.loser, r.draw, r.outcome_reason, r.blockchain_status]).to eq([nil, nil, true, "tie", "skipped"])
      expect(session.reload.winner).to be_nil
      expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
      expect(p2_cards.size).to eq(3)
    end

    it "reveals only the two picked cards, with server-read burn power" do
      r = play(2, 0)
      expect(r.reveal["player1"]).to eq("wallet" => p1.wallet_address, "picked_index" => 2,
                                        "picked_card" => { "token_id" => theirs[2], "burn_power" => 5 })
      expect(r.reveal["player2"]["picked_card"]).to eq("token_id" => mine[0], "burn_power" => 1)
      expect(r.reveal.to_json).not_to include(theirs[0], mine[1]) # the rest of both hands stays hidden
    end
  end

  describe "simulated games" do
    it "moves the card the winner picked from the loser to the winner" do
      play(2, 0) # p2's 5 beats p1's 1: p2 wins, taking p1's 1st card
      expect(SimulatedNft.for_wallet(p2.wallet_address).pluck(:token_id)).to include(mine[0])
      expect(SimulatedNft.for_wallet(p1.wallet_address).pluck(:token_id)).not_to include(mine[0])
      expect(SimulatedNft.for_wallet(p2.wallet_address).count).to eq(4)
      expect(SimulatedNft.for_wallet(p1.wallet_address).count).to eq(2)
    end

    it "moves the picked card to player1 when player1 wins" do
      play(0, 2)
      expect(SimulatedNft.for_wallet(p1.wallet_address).pluck(:token_id)).to include(theirs[0])
    end

    it "moves nothing on a draw" do
      SimulatedNft.where(token_id: theirs[2]).update_all(burn_power: 10)
      play(2, 2)
      expect(SimulatedNft.for_wallet(p1.wallet_address).count).to eq(3)
      expect(SimulatedNft.for_wallet(p2.wallet_address).count).to eq(3)
    end
  end

  describe "gating and validation" do
    it "does not accept a pick until both players locked their cards" do
      expect(pick(session, p1, 0).error).to match(/lock your cards/)
      lock_cards(session, p1, mine)
      expect(pick(session, p1, 0).error).to match(/opponent has not locked/)
    end

    it "rejects an index outside 0..2 or a non-integer" do
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
      [3, -1, "1", nil, 1.5].each { |bad| expect(pick(session, p1, bad).error).to match(/index must be 0\.\.2/) }
    end

    it "rejects fewer/more than 3 cards, duplicates, and cards without token_id" do
      expect(lock_cards(session, p1, mine.first(2)).error).to match(/array of 3/)
      expect(lock_cards(session, p1, [mine[0]] * 3).error).to match(/distinct/)
      expect(submit_move(session, p1, "select_cards", { "cards" => [{}, {}, {}] }).error).to match(/token_id/)
    end

    it "rejects unknown move types" do
      expect(submit_move(session, p1, "guess_order", {}).error).to match(/Invalid move payload/)
    end
  end

  describe "#public_state: cards are face down" do
    it "never exposes the opponent's token_ids or burn power, before or after locking" do
      lock_cards(session, p1, mine)
      expect(session.engine.public_state(p2)).to include(cards_locked: false, opponent_submitted: ["select_cards"], my_cards: nil)

      lock_cards(session, p2, theirs)
      state = session.engine.public_state(p1)
      expect(state).to include(cards_locked: true, submitted_moves: ["select_cards"], opponent_submitted: ["select_cards"], my_pick: nil)
      expect(state[:my_cards].map { |c| c["token_id"] }).to eq(mine)
      expect(state.to_json).not_to include(*theirs)
    end

    it "includes my own pick once made" do
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
      pick(session, p1, 1)
      expect(session.engine.public_state(p1)[:my_pick]).to eq(1)
      expect(session.engine.public_state(p2)[:my_pick]).to be_nil
    end
  end
end
