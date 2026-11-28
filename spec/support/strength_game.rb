# Helpers to play the Strength game in specs (sessions use game_type "strength").
module StrengthGameHelpers
  # Creates simulated NFTs for `player`; returns their token_ids (in pick order).
  def sim_cards_for(player, powers = [1, 2, 3])
    powers.each_with_index.map do |bp, i|
      create(:simulated_nft, wallet_address: player.wallet_address, token_id: "#{player.id}-#{i}", burn_power: bp).token_id
    end
  end

  def chain_cards_for(player, ids, powers: nil, chain: fake_chain)
    ids.each_with_index { |id, i| chain.give(player.wallet_address, id, burn_power: (powers || [1, 2, 3])[i]) }
    ids
  end

  def strength_session(attrs = {})
    create(:game_session, { game_type: "strength", status: "active" }.merge(attrs))
  end

  def cards_payload(ids) = { "cards" => ids.map { |id| { "token_id" => id } } }

  def submit_move(session, player, type, payload)
    Games::SubmitMove.new(session: session, player: player, move_type: type, payload: payload).call
  end

  def lock_cards(session, player, ids) = submit_move(session, player, "select_cards", cards_payload(ids))

  def pick(session, player, index) = submit_move(session, player, "guess_card", { "index" => index })

  # Both players pick for the current round (p1 first); returns p2's SubmitMove::Result.
  def play_round(session, p1, p2, i1, i2)
    pick(session, p1, i1)
    pick(session, p2, i2)
  end
end

RSpec.configure { |c| c.include StrengthGameHelpers }
