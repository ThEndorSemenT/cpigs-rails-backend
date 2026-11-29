require "rails_helper"

RSpec.describe Games::ResolveSession do
  let(:p1) { create(:player) }
  let(:p2) { create(:player) }
  let(:session) { strength_session(player1: p1, player2: p2, simulation: false) }
  let(:c1) { chain_cards_for(p1, %w[11 12 13], powers: [1, 2, 3]) }
  let(:c2) { chain_cards_for(p2, %w[21 22 23], powers: [4, 5, 6]) }

  # Plays a real (non-simulated) game up to the point where the job would resolve it.
  # p1 picks index `i1` of p2's cards (powers 4,5,6); p2 picks index `i2` of p1's cards (powers 1,2,3).
  def play_real(i1:, i2:)
    lock_cards(session, p1, c1)
    lock_cards(session, p2, c2)
    pick(session, p1, i1)
    pick(session, p2, i2)
    session.reload
  end

  it "records a decisive human game as awaiting_stakes (stake rule is OPEN) and does not enqueue the chain job" do
    play_real(i1: 2, i2: 0)
    result = described_class.new(session).call
    expect(result).to have_attributes(winner: p2, loser: p1, draw: false, blockchain_status: "awaiting_stakes",
                                      token_id_lost: nil, token_id_to_add_power: nil)
    expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
  end

  it "enqueues the chain job (after commit) once the stakes are decided and valid" do
    play_real(i1: 2, i2: 0)
    allow(Games::StakeSelection).to receive(:call).and_return(
      Games::StakeSelection::Selection.new(token_id_lost: c1.first, token_id_to_add_power: c2.last)
    )
    result = described_class.new(session).call
    expect(result).to have_attributes(blockchain_status: "pending", token_id_lost: c1.first, token_id_to_add_power: c2.last)
    expect(Blockchain::NotifyResultJob).to have_been_enqueued.with(result.id)
  end

  it "rejects stakes that violate ownership (loser must own lost, winner must own power)" do
    play_real(i1: 2, i2: 0)
    allow(Games::StakeSelection).to receive(:call).and_return(
      Games::StakeSelection::Selection.new(token_id_lost: c2.first, token_id_to_add_power: c2.last) # lost card is the WINNER's
    )
    expect(described_class.new(session).call.blockchain_status).to eq("awaiting_stakes")
  end

  it "is idempotent: a second call returns the same result and creates nothing new" do
    play_real(i1: 2, i2: 0)
    first = described_class.new(session).call
    expect { described_class.new(session).call }.not_to change(GameResult, :count)
    expect(described_class.new(session.reload).call).to eq(first)
  end

  it "never sends draws on-chain" do
    chain_cards_for(p2, c2, powers: [1, 2, 3]) # equal powers → tie
    play_real(i1: 0, i2: 0)
    result = described_class.new(session).call
    expect(result).to have_attributes(draw: true, winner: nil, loser: nil, blockchain_status: "skipped")
    expect(Blockchain::NotifyResultJob).not_to have_been_enqueued
  end

  it "broadcasts game_resolved with the reveal of both orders" do
    play_real(i1: 2, i2: 0)
    expect { described_class.new(session).call }
      .to have_broadcasted_to("game_session_#{session.id}")
      .with(hash_including(type: "game_resolved", draw: false, winner_wallet: p2.wallet_address,
                           reveal: hash_including("player1" => hash_including("picked_index" => 2))))
  end

  it "ignores a session that is not resolving" do
    expect(described_class.new(session).call).to be_nil
    expect(GameResult.count).to eq(0)
  end

  describe "GameResult#apply_stakes!" do
    it "validates ownership, stores the stakes and enqueues the job" do
      play_real(i1: 2, i2: 0)
      result = described_class.new(session).call
      expect { result.apply_stakes!(Games::StakeSelection::Selection.new(token_id_lost: c2.first, token_id_to_add_power: c2.last)) }
        .to raise_error(ArgumentError, /Invalid stakes/)

      result.apply_stakes!(Games::StakeSelection::Selection.new(token_id_lost: c1.first, token_id_to_add_power: c2.first))
      expect(result.reload).to have_attributes(blockchain_status: "pending", token_id_lost: c1.first)
      expect(Blockchain::NotifyResultJob).to have_been_enqueued.with(result.id)
    end
  end
end
