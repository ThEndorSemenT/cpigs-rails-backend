require "rails_helper"

RSpec.describe Games::ResolveSession do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: false) }
  let(:c1) { chain_cards_for(p1, %w[11 12 13], powers: [1, 2, 3]) }
  let(:c2) { chain_cards_for(p2, %w[21 22 23], powers: [4, 5, 6]) }

  # Plays a real (non-simulated) game up to the point where the job would resolve it.
  # Each round: p1 picks p2's card `i1` (powers 4,5,6); p2 picks p1's card `i2` (powers 1,2,3). p2 wins every
  # round (p2's cards 4..6 are higher than p1's 1..3), claiming p1's cards 0,1,2 in the default order.
  def play_real(picks: [[0, 0], [1, 1], [2, 2]])
    lock_cards(session, p1, c1)
    lock_cards(session, p2, c2)
    picks.each_with_index do |(i1, i2), n|
      play_round(session, p1, p2, i1, i2)
      # Real sessions resolve rounds in a job; the last round is left for ResolveSession (the test's subject).
      Games::ResolveRounds.new(session.reload).call if n < picks.size - 1
    end
    session.reload
  end

  def rounds = session.reload.rounds

  it "records rounds 1 and 2 via the job path while the game is still on, and round 3 + the game when resolving" do
    lock_cards(session, p1, c1)
    lock_cards(session, p2, c2)
    play_round(session, p1, p2, 0, 0)
    expect(Games::ResolveRoundsJob).to have_been_enqueued.with(session.id)
    expect(rounds).to be_empty # real sessions resolve in the job

    Games::ResolveRounds.new(session).call
    expect(rounds.map(&:round)).to eq([1])
    expect(session.reload.status).to eq("playing")
  end

  it "records every claimed card of a decisive human game as awaiting_stakes (stake rule is OPEN); nothing on-chain" do
    play_real
    result = described_class.new(session).call
    expect(result).to have_attributes(winner: p2, loser: p1, draw: false, outcome_reason: "most_rounds_won",
                                      blockchain_status: "skipped", token_id_lost: nil)
    expect(rounds.map { |r| [r.winner, r.claimed_token_id, r.blockchain_status] })
      .to eq([[p2, "11", "awaiting_stakes"], [p2, "12", "awaiting_stakes"], [p2, "13", "awaiting_stakes"]])
    expect(result.result_payload).to include(blockchain_status: "awaiting_stakes")
    expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
  end

  it "enqueues one chain job per claimed card (after commit) once the stakes are decided and valid" do
    allow(Games::StakeSelection).to receive(:call) do |claimed_token_id:, **|
      Games::StakeSelection::Selection.new(token_id_lost: claimed_token_id, token_id_to_add_power: c2.last)
    end
    play_real
    described_class.new(session).call

    expect(rounds.map(&:blockchain_status)).to eq(%w[pending pending pending])
    expect(rounds.map(&:token_id_lost)).to eq(c1)
    rounds.each { |r| expect(Blockchain::NotifyResultJob).to have_been_enqueued.with(r.id, 0, "GameRound") }
  end

  it "rejects stakes that violate ownership (loser must own lost, winner must own power)" do
    allow(Games::StakeSelection).to receive(:call).and_return(
      Games::StakeSelection::Selection.new(token_id_lost: c2.first, token_id_to_add_power: c2.last) # lost card is the WINNER's
    )
    play_real
    described_class.new(session).call
    expect(rounds.map(&:blockchain_status).uniq).to eq(["awaiting_stakes"])
  end

  it "is idempotent: a second call returns the same result and creates nothing new" do
    play_real
    first = described_class.new(session).call
    expect { described_class.new(session).call }.not_to change { [GameResult.count, GameRound.count] }
    expect(described_class.new(session.reload).call).to eq(first)
  end

  it "never sends draws on-chain, and a drawn round claims nothing" do
    chain_cards_for(p2, c2, powers: [1, 2, 3]) # equal powers → every round ties
    play_real
    result = described_class.new(session).call
    expect(result).to have_attributes(draw: true, winner: nil, loser: nil, blockchain_status: "skipped")
    expect(rounds.map { |r| [r.draw, r.claimed_token_id, r.blockchain_status] }.uniq).to eq([[true, nil, "skipped"]])
    expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
  end

  it "broadcasts round_resolved per round, then game_resolved with the rounds won and the claimed cards" do
    lock_cards(session, p1, c1)
    lock_cards(session, p2, c2)
    play_round(session, p1, p2, 0, 0)
    Games::ResolveRounds.new(session.reload).call
    play_round(session, p1, p2, 1, 1)
    Games::ResolveRounds.new(session.reload).call
    play_round(session, p1, p2, 2, 2)
    expect { described_class.new(session.reload).call }
      .to have_broadcasted_to("game_session_#{session.id}").with(hash_including(type: "round_resolved", round: 3))
      .and have_broadcasted_to("game_session_#{session.id}")
      .with(hash_including(type: "game_resolved", draw: false, winner_wallet: p2.wallet_address,
                           rounds_won: { p1.wallet_address => 0, p2.wallet_address => 3 }))
  end

  it "ignores a session that is not resolving" do
    expect(described_class.new(session).call).to be_nil
    expect(GameResult.count).to eq(0)
  end

  describe "GameRound#apply_stakes!" do
    it "validates ownership, stores the stakes and enqueues the job" do
      play_real
      described_class.new(session).call
      round = rounds.first
      expect { round.apply_stakes!(Games::StakeSelection::Selection.new(token_id_lost: c2.first, token_id_to_add_power: c2.last)) }
        .to raise_error(ArgumentError, /Invalid stakes/)

      round.apply_stakes!(Games::StakeSelection::Selection.new(token_id_lost: c1.first, token_id_to_add_power: c2.first))
      expect(round.reload).to have_attributes(blockchain_status: "pending", token_id_lost: c1.first)
      expect(Blockchain::NotifyResultJob).to have_been_enqueued.with(round.id, 0, "GameRound")
    end
  end
end
