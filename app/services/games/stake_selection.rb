module Games
  # OPEN(product): how `token_id_lost` (loser's card transferred to the winner) and
  # `token_id_to_add_power` (winner's card that gets +2 burn power) are determined is NOT
  # defined yet (the team has been asked). Until it is, `.call` returns nil and the
  # GameResult stays `awaiting_stakes` — nothing is sent on-chain.
  #
  # When defined: implement ONLY `.call` (auto rule) or feed a winner's choice into
  # GameResult#apply_stakes!. Both paths are validated by `.valid?`.
  module StakeSelection
    Selection = Struct.new(:token_id_lost, :token_id_to_add_power, keyword_init: true)

    # → Selection or nil (undefined / not decided yet).
    # `claimed_token_id`: the card a Strength round claimed (always the `token_id_lost`); nil for other games.
    def self.call(session:, winner:, loser:, claimed_token_id: nil)
      nil
    end

    # The loser must own the lost card and the winner the power card. Ownership was verified
    # when the cards were locked (Cards::Verifier), so the cards must come from those selections.
    def self.valid?(session:, winner:, loser:, selection:)
      return false unless winner && loser && selection

      card_ids = lambda do |player|
        session.moves.find_by(player_id: player.id, move_type: "select_cards")
               &.payload&.dig("cards").to_a.map { |c| c["token_id"].to_s }
      end
      card_ids.call(loser).include?(selection.token_id_lost.to_s) &&
        card_ids.call(winner).include?(selection.token_id_to_add_power.to_s)
    end
  end
end
