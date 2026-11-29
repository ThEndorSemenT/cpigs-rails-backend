require "rails_helper"

RSpec.describe Games::StrengthEngine do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: true) }
  let!(:mine)   { sim_cards_for(p1, [1, 2, 10]) }
  let!(:theirs) { sim_cards_for(p2, [3, 4, 5]) }

  # p1 picks `i1` of p2's cards, p2 picks `i2` of p1's cards, in round 1.
  def play(i1, i2)
    lock_cards(session, p1, mine)
    lock_cards(session, p2, theirs)
    play_round(session, p1, p2, i1, i2)
    session.reload.rounds.first
  end

  describe "round comparison: the owner of the higher picked card wins and claims the lower one" do
    it "player2 wins the round when their card (picked by p1) is higher, and claims player1's lower card" do
      r = play(2, 0) # p1 picked p2's 5, p2 picked p1's 1
      expect([r.winner, r.loser, r.draw, r.outcome_reason, r.claimed_token_id]).to eq([p2, p1, false, "higher_burn_power", mine[0]])
    end

    it "player1 wins the round when their card (picked by p2) is higher, and claims player2's lower card" do
      r = play(0, 2) # p1 picked p2's 3, p2 picked p1's 10
      expect([r.winner, r.loser, r.draw, r.claimed_token_id]).to eq([p1, p2, false, theirs[0]])
    end

    # OPEN(product): equal Burn Power is not defined in the manual. Draw until confirmed (#judge).
    it "is a draw on equal Burn Power: no winner, no claim, nothing on-chain" do
      SimulatedNft.where(token_id: theirs[2]).update_all(burn_power: 10) # p2's index 2 now ties with p1's index 2
      r = play(2, 2)
      expect([r.winner, r.loser, r.draw, r.outcome_reason, r.claimed_token_id, r.blockchain_status])
        .to eq([nil, nil, true, "tie", nil, "skipped"])
      expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
    end

    it "reveals only the two picked cards, with server-read burn power" do
      r = play(2, 0)
      expect(r.reveal["player1"]).to eq("wallet" => p1.wallet_address, "picked_index" => 2,
                                        "picked_card" => { "token_id" => theirs[2], "burn_power" => 5 })
      expect(r.reveal["player2"]["picked_card"]).to eq("token_id" => mine[0], "burn_power" => 1)
      expect(r.reveal.to_json).not_to include(theirs[0], mine[1]) # the rest of both hands stays hidden
    end
  end

  describe "3 rounds" do
    before do
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
    end

    it "keeps the game going after rounds 1 and 2 and resolves it after round 3 (most rounds won)" do
      expect(play_round(session, p1, p2, 2, 0)).to have_attributes(resolution_triggered: true, game_result: nil) # p2's 5 v p1's 1 → p2
      expect(session.reload).to have_attributes(status: "playing")
      play_round(session, p1, p2, 1, 1) # p2's 4 v p1's 2 → p2 again
      res = play_round(session, p1, p2, 0, 2) # p2's 3 v p1's 10 → p1

      expect(session.reload.rounds.map { |r| [r.round, r.winner, r.claimed_token_id] })
        .to eq([[1, p2, mine[0]], [2, p2, mine[1]], [3, p1, theirs[0]]])
      expect(res.game_result).to have_attributes(winner: p2, loser: p1, draw: false, outcome_reason: "most_rounds_won",
                                                 blockchain_status: "skipped")
      expect(session.status).to eq("resolved")
    end

    # OPEN(product): equal rounds = draw (#judge_game).
    it "is a draw when each player wins the same number of rounds (a drawn round counts for nobody)" do
      other = strength_session(player1: p1, player2: p2, simulation: true)
      SimulatedNft.where(token_id: theirs[1]).update_all(burn_power: 2) # ties with p1's idx1 (2); read when locking
      lock_cards(other, p1, mine)
      lock_cards(other, p2, theirs)
      play_round(other, p1, p2, 2, 0) # p2 wins (5 v 1)
      play_round(other, p1, p2, 0, 2) # p1 wins (3 v 10)
      res = play_round(other, p1, p2, 1, 1) # 2 v 2 → drawn round
      expect(other.reload.rounds.last).to have_attributes(draw: true, claimed_token_id: nil)
      expect(res.game_result).to have_attributes(draw: true, winner: nil, loser: nil, outcome_reason: "tie")
      expect(other.winner).to be_nil
    end

    it "moves each claimed card in simulated_nfts as the rounds resolve (the game's net for the winner: +2 / -1)" do
      play_round(session, p1, p2, 2, 0)
      expect(SimulatedNft.for_wallet(p2.wallet_address).pluck(:token_id)).to include(mine[0])
      expect(SimulatedNft.for_wallet(p1.wallet_address).pluck(:token_id)).not_to include(mine[0])

      play_round(session, p1, p2, 1, 1)
      play_round(session, p1, p2, 0, 2)
      expect(SimulatedNft.for_wallet(p1.wallet_address).count).to eq(3 - 2 + 1)
      expect(SimulatedNft.for_wallet(p2.wallet_address).count).to eq(3 + 2 - 1)
      expect(SimulatedNft.for_wallet(p1.wallet_address).pluck(:token_id)).to include(theirs[0])
    end

    it "moves nothing on a draw round" do
      other = strength_session(player1: p1, player2: p2, simulation: true)
      SimulatedNft.where(token_id: theirs[2]).update_all(burn_power: 10) # ties with p1's idx2
      lock_cards(other, p1, mine)
      lock_cards(other, p2, theirs)
      play_round(other, p1, p2, 2, 2)
      expect(SimulatedNft.count).to eq(6)
      expect(SimulatedNft.for_wallet(p1.wallet_address).count).to eq(3)
    end

    it "rejects an index picked in an earlier round" do
      play_round(session, p1, p2, 2, 0)
      expect(pick(session, p1, 2).error).to match(/already picked in an earlier round/)
      expect(pick(session, p1, 1).error).to be_nil
    end

    it "rejects a second pick in the same round" do
      pick(session, p1, 2)
      expect(pick(session, p1, 1).error).to match(/already picked this round/)
    end

    it "rejects picking a 4th time" do
      3.times { |i| play_round(session, p1, p2, i, i) }
      expect(pick(session, p1, 0).error).to match(/not accepting moves/)
    end

    it "does not resolve a round until both picked, and a round cannot be skipped ahead" do
      pick(session, p1, 2)
      expect(session.reload.rounds).to be_empty
      pick(session, p2, 0)
      expect(session.reload.rounds.size).to eq(1)
    end

    it "gives the next round a fresh move deadline" do
      session.update!(move_deadline_at: 5.seconds.from_now)
      play_round(session, p1, p2, 2, 0)
      expect(session.reload.move_deadline_at).to be > 30.seconds.from_now
      expect(Games::MoveDeadlineJob).to have_been_enqueued.at(session.move_deadline_at)
    end

    it "broadcasts round_resolved after every round, including the last, and game_resolved after round 3" do
      msgs = []
      allow(ActionCable.server).to receive(:broadcast) { |_c, m| msgs << m }
      play_round(session, p1, p2, 2, 0)
      play_round(session, p1, p2, 1, 1)
      play_round(session, p1, p2, 0, 2)

      expect(msgs.map { |m| m[:type] }.grep(/resolved/)).to eq(%w[round_resolved round_resolved round_resolved game_resolved])
      first = msgs.find { |m| m[:type] == "round_resolved" }
      expect(first).to include(round: 1, draw: false, winner_wallet: p2.wallet_address, claimed_token_id: mine[0],
                               score: { player1: 0, player2: 1 })
      expect(first[:reveal]["player1"]["picked_card"]).to eq("token_id" => theirs[2], "burn_power" => 5)
      final = msgs.find { |m| m[:type] == "game_resolved" }
      expect(final).to include(draw: false, winner_wallet: p2.wallet_address, loser_wallet: p1.wallet_address,
                               rounds_won: { p1.wallet_address => 1, p2.wallet_address => 2 },
                               blockchain_status: "skipped")
      expect(final[:claimed]).to eq([
        { round: 1, token_id: mine[0],   from_wallet: p1.wallet_address, to_wallet: p2.wallet_address },
        { round: 2, token_id: mine[1],   from_wallet: p1.wallet_address, to_wallet: p2.wallet_address },
        { round: 3, token_id: theirs[0], from_wallet: p2.wallet_address, to_wallet: p1.wallet_address }
      ])
      expect(final).not_to include(:reveal, :token_id_lost)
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
      expect(state).to include(cards_locked: true, round: 1, rounds_total: 3, submitted_moves: ["select_cards"],
                               opponent_submitted: ["select_cards"], my_pick: nil, picked_indexes: [], rounds: [])
      expect(state[:my_cards].map { |c| c["token_id"] }).to eq(mine)
      expect(state.to_json).not_to include(*theirs)
    end

    it "includes my own pick this round, and only that the opponent picked" do
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
      pick(session, p1, 1)
      expect(session.engine.public_state(p1)).to include(my_pick: 1, submitted_moves: %w[select_cards guess_card])
      expect(session.engine.public_state(p2)).to include(my_pick: nil, opponent_submitted: %w[select_cards guess_card])
      expect(session.engine.public_state(p2).to_json).not_to include(*mine)
    end

    it "resumes at the right round: picked_indexes, the revealed rounds, and nothing of unrevealed cards" do
      lock_cards(session, p1, mine)
      lock_cards(session, p2, theirs)
      play_round(session, p1, p2, 2, 0) # p2 wins, claims mine[0]
      pick(session, p1, 1)

      s1 = session.reload.engine.public_state(p1)
      expect(s1).to include(round: 2, my_pick: 1, picked_indexes: [2])
      expect(s1[:rounds]).to eq([{ round: 1, draw: false, forfeited: false, winner_wallet: p2.wallet_address,
                                   my_picked_card:    { "token_id" => theirs[2], "burn_power" => 5 },
                                   their_picked_card: { "token_id" => mine[0], "burn_power" => 1 },
                                   claimed_token_id: mine[0], blockchain_status: "skipped" }])
      s2 = session.engine.public_state(p2)
      expect(s2[:rounds].first).to include(my_picked_card: { "token_id" => mine[0], "burn_power" => 1 },
                                           their_picked_card: { "token_id" => theirs[2], "burn_power" => 5 })
      expect(s2[:picked_indexes]).to eq([0])
      expect(s1.to_json).not_to include(theirs[0], theirs[1]) # unrevealed cards stay hidden
    end
  end
end
