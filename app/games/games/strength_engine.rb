# "Strength" game (see docs/GAME_RULES.md in the frontend repo) — 3 rounds:
#
#   1. Selection  select_cards: each player locks 3 cards, FACE DOWN.
#                 { cards: [{ token_id: "123" }, x3] }
#                 A client-sent burn_power is ignored: the server reads it (Cards::Verifier).
#   2. Rounds     guess_card, ROUNDS_TOTAL times: each round both players pick ONE of the opponent's cards
#                 (their position). { index: 0|1|2 } — index into the opponent's `select_cards` array.
#                 Only allowed once BOTH players have locked their cards. An index cannot be picked twice by
#                 the same player; a player's n-th `guess_card` move is their round-n pick.
#   3. Comparison when both picked, the two cards are turned face up; the owner of the higher Burn Power card
#                 wins the round and CLAIMS the other (lower) card, which the loser owned. Each player's pick
#                 is a card of the OPPONENT's, so you lose your card if it is lower than the one your
#                 opponent picked. Equal Burn Power: no winner, no claim.
#   Game winner = most rounds won; equal = draw (OPEN, see #judge_game).
#
# A round is "resolved" once its GameRound row exists (Games::ResolveRounds); that row also carries the
# round's on-chain settlement. Moves never carry a round number: it is the order of the player's picks.
# Missing the move deadline mid-game forfeits the remaining rounds (#forfeiting_player, Games::MoveTimeout).
#
# Cards are face down until a round reveals them: nothing about the opponent's cards (token_ids,
# burn power) is exposed before the round that turns them face up — see #public_state.
#
# NOT in this engine yet (see docs/GAME_API.md "Open items"): the burn-1-card unlock, matching by
# total Burn Power tiers, and the CPU path (cpu_moves/player2_or_cpu are kept as they were; CPU games
# are not playable in rounds).
module Games
  class StrengthEngine < BaseEngine
    MOVE_SELECT_CARDS   = "select_cards"
    MOVE_GUESS_CARD     = "guess_card"
    REQUIRED_CARD_COUNT = 3
    ROUNDS_TOTAL        = 3

    def valid_move?(player, move_type, payload)
      validate(player, move_type, payload).nil?
    end

    def prepare_move(player, move_type, payload)
      if (error = validate(player, move_type, payload))
        return PreparedMove.new(error: "Invalid move payload for #{move_type}: #{error}")
      end
      return PreparedMove.new(payload: { "index" => fetch(payload, "index") }) unless move_type == MOVE_SELECT_CARDS

      ids    = fetch(payload, "cards").map { |c| token_id_value(c) }
      result = Cards::Verifier.call(session: session, player: player, token_ids: ids)
      unless result.ok?
        # Our failure (e.g. RPC down) is not an invalid payload: no "Invalid move" wording.
        message = result.retryable ? result.error : "Invalid move payload for #{move_type}: #{result.error}"
        return PreparedMove.new(error: message, retryable: result.retryable)
      end

      PreparedMove.new(payload: { "cards" => result.cards })
    end

    # `guess_card` is played once per round.
    def repeatable_move?(move_type) = move_type == MOVE_GUESS_CARD

    # Every round was picked by both players (the game can be resolved).
    def all_moves_submitted?
      active_players.all? do |player|
        move_payload(player, MOVE_SELECT_CARDS).present? && picks(player).size >= ROUNDS_TOTAL
      end
    end

    # Both players picked for a round that has no GameRound row yet.
    def round_ready?
      cards_locked? && active_players.size == 2 && active_players.all? { |p| picks(p).size > resolved_count }
    end

    # Outcomes (not yet persisted) of the rounds that can be resolved now, in order: rounds both players
    # picked, plus — after a forfeit — every remaining round.
    def resolvable_rounds
      (resolved_count + 1..ROUNDS_TOTAL).take_while { |n| forfeited_round?(n) || both_picked?(n) }.map { |n| round_outcome(n) }
    end

    # Whole game, from the persisted rounds → { winner:, loser:, draw:, reason:, reveal: }
    def resolve!
      wins1 = session.rounds.count { |r| r.winner_id == player1.id }
      wins2 = session.rounds.count { |r| r.winner_id.present? && r.winner_id == player2_or_cpu&.id }
      seat, reason = judge_game(wins1, wins2)
      {
        winner: seat == :player1 ? player1 : (seat == :player2 ? player2_or_cpu : nil),
        loser:  seat == :player1 ? player2_or_cpu : (seat == :player2 ? player1 : nil),
        draw:   seat.nil?,
        reason: reason,
        reveal: {} # cards are revealed round by round (GameRound#reveal)
      }
    end

    # Settlement is per claimed card (GameRound), never for the game as a whole.
    def settles_per_round? = true

    # The player who missed the current round's deadline, when exactly one did (→ they forfeit the
    # remaining rounds). nil when nobody locked/picked yet, or when both missed: the session expires.
    def forfeiting_player
      return nil unless cards_locked? && active_players.size == 2

      missing = active_players.select { |p| picks(p).size <= resolved_count }
      missing.size == 1 ? missing.first : nil
    end

    # Unchanged from the original engine: the CPU path is out of scope for now.
    def cpu_moves
      cards = REQUIRED_CARD_COUNT.times.map { |i| { token_id: "cpu_card_#{i}", burn_power: rand(1..15) } }
      highest_index = cards.each_with_index.max_by { |c, _| c[:burn_power] }.last
      [
        { move_type: MOVE_SELECT_CARDS, payload: { cards: cards } },
        { move_type: MOVE_GUESS_CARD,   payload: { index: highest_index } }
      ]
    end

    # Safe to send to a client: the viewer's own cards and picks, only *that* the opponent locked /
    # picked this round, and the rounds already revealed. Never the opponent's token_ids or burn
    # power otherwise (their cards are face down).
    def public_state(viewer)
      opponent  = viewer && (viewer == player1 ? player2_or_cpu : player1)
      rounds    = session.rounds.to_a
      resolved  = rounds.size
      my_picks  = viewer ? picks(viewer) : []
      opp_picks = opponent ? picks(opponent) : []
      {
        cards_locked:       cards_locked?,
        round:              [resolved + 1, ROUNDS_TOTAL].min,
        rounds_total:       ROUNDS_TOTAL,
        submitted_moves:    viewer ? submitted_types(viewer, my_picks.size > resolved) : [],
        opponent_submitted: opponent ? submitted_types(opponent, opp_picks.size > resolved) : [],
        my_cards:           viewer ? (move_payload(viewer, MOVE_SELECT_CARDS)&.dig("cards")) : nil,
        my_pick:            resolved < ROUNDS_TOTAL ? my_picks[resolved] : nil,
        picked_indexes:     my_picks.first(resolved),
        rounds:             rounds.map { |r| round_state(r, viewer) }
      }
    end

    # Both players locked their 3 cards (the pick phase can start).
    def cards_locked?
      active_players.all? { |player| move_payload(player, MOVE_SELECT_CARDS).present? } &&
        active_players.size == (session.is_vs_cpu ? 1 : 2)
    end

    private

    # ── Comparison (manual: "the card with the most Burn Power wins") ─────────
    # OPEN(product): equal Burn Power is not defined in the manual — treated as a draw
    # (no winner, no claim) until the team decides. Only place that encodes it.
    def judge(power1, power2)
      if    power1 > power2 then [:player1, "higher_burn_power"]
      elsif power2 > power1 then [:player2, "higher_burn_power"]
      else                       [nil, "tie"]
      end
    end

    # OPEN(product): the game winner is whoever won more rounds; equal rounds = draw. Only place that encodes it.
    def judge_game(wins1, wins2)
      if    wins1 > wins2 then [:player1, "most_rounds_won"]
      elsif wins2 > wins1 then [:player2, "most_rounds_won"]
      else                     [nil, "tie"]
      end
    end

    def round_outcome(n)
      opponent = player2_or_cpu
      return forfeit_outcome(n) if forfeited_round?(n)

      pick1 = picked_card(player1, opponent, n)
      pick2 = picked_card(opponent, player1, n)
      # pick1 is player2's card, pick2 is player1's: the owner of the higher card wins, so the seats are
      # swapped. The winner claims the loser's card — the lower of the two picks.
      seat, reason = judge(pick2["burn_power"], pick1["burn_power"])
      claimed = { player1: pick1, player2: pick2 }[seat]
      {
        round: n, draw: seat.nil?, forfeited: false, reason: reason,
        winner: seat == :player1 ? player1 : (seat == :player2 ? opponent : nil),
        loser:  seat == :player1 ? opponent : (seat == :player2 ? player1 : nil),
        claimed_token_id: claimed && claimed["token_id"].to_s,
        # Only the two picked cards are turned face up; the rest of both hands stays hidden.
        reveal: { "player1" => seat_reveal(player1, pick1, picks(player1)[n - 1]),
                  "player2" => seat_reveal(opponent, pick2, picks(opponent)[n - 1]) }
      }
    end

    # OPEN(product): a forfeited round is won by the opponent but claims nothing (no card was picked).
    def forfeit_outcome(n)
      loser  = forfeit_player
      winner = loser == player1 ? player2_or_cpu : player1
      { round: n, draw: false, forfeited: true, reason: "forfeit", winner: winner, loser: loser, claimed_token_id: nil, reveal: {} }
    end

    def forfeit_info = session.metadata&.dig("forfeit")

    def forfeit_player
      id = forfeit_info&.dig("player_id")
      id && active_players.find { |p| p.id == id }
    end

    def forfeited_round?(n) = forfeit_info.present? && n >= forfeit_info["from_round"].to_i

    def both_picked?(n) = active_players.size == 2 && active_players.all? { |p| picks(p).size >= n }

    def resolved_count = session.rounds.count

    # ── Validation (DB-only, no chain access) ─────────────────────────────────
    def validate(player, move_type, payload)
      case move_type
      when MOVE_SELECT_CARDS then validate_select_cards(payload)
      when MOVE_GUESS_CARD   then validate_guess_card(player, payload)
      else "unknown move type"
      end
    end

    def validate_select_cards(payload)
      cards = fetch(payload, "cards")
      return "cards must be an array of #{REQUIRED_CARD_COUNT}" unless cards.is_a?(Array) && cards.size == REQUIRED_CARD_COUNT
      return "each card needs a token_id" unless cards.all? { |c| c.respond_to?(:key?) && token_id_value(c).present? }
      return "cards must be #{REQUIRED_CARD_COUNT} distinct token_ids" unless cards.map { |c| token_id_value(c) }.uniq.size == REQUIRED_CARD_COUNT

      nil
    end

    def validate_guess_card(player, payload)
      return "lock your cards before picking" if move_payload(player, MOVE_SELECT_CARDS).blank?
      return "opponent has not locked their cards yet" unless cards_locked?

      index = fetch(payload, "index")
      return "index must be 0..#{REQUIRED_CARD_COUNT - 1}" unless index.is_a?(Integer) && index.between?(0, REQUIRED_CARD_COUNT - 1)

      mine = picks(player)
      return "all #{ROUNDS_TOTAL} rounds already picked" if mine.size >= ROUNDS_TOTAL
      return "already picked this round" if mine.size > resolved_count
      return "card already picked in an earlier round" if mine.include?(index)

      nil
    end

    # ── Data access ───────────────────────────────────────────────────────────
    def active_players  = [player1, player2_or_cpu].compact
    def player2_or_cpu  = session.is_vs_cpu ? nil : player2

    # Indexes `player` picked, in round order (their n-th pick is their round-n pick).
    def picks(player)
      session.moves.for_player(player).where(move_type: MOVE_GUESS_CARD).order(:sequence).map { |m| m.payload["index"] }
    end

    # The opponent's card that `guesser` picked in round `n`.
    def picked_card(guesser, opponent, n)
      move_payload(opponent, MOVE_SELECT_CARDS)["cards"][picks(guesser)[n - 1].to_i]
    end

    def seat_reveal(player, card, index)
      { "wallet" => player&.wallet_address, "picked_index" => index,
        "picked_card" => { "token_id" => card["token_id"].to_s, "burn_power" => card["burn_power"].to_i } }
    end

    # What the viewer may know about a resolved round (see docs/GAME_API.md `state.rounds`).
    def round_state(round, viewer)
      seat  = viewer && (viewer == player1 ? "player1" : "player2")
      other = seat == "player1" ? "player2" : "player1"
      {
        round: round.round, draw: round.draw, forfeited: round.forfeited,
        winner_wallet: round.winner&.wallet_address,
        my_picked_card:    seat && round.reveal.dig(seat, "picked_card"),
        their_picked_card: seat && round.reveal.dig(other, "picked_card"),
        claimed_token_id:  round.claimed_token_id,
        blockchain_status: round.blockchain_status
      }
    end

    # Move types `player` submitted for the current round ("guess_card" only once picked this round).
    def submitted_types(player, picked_this_round)
      types = move_payload(player, MOVE_SELECT_CARDS).present? ? [MOVE_SELECT_CARDS] : []
      types << MOVE_GUESS_CARD if picked_this_round
      types
    end

    # ── Payload helpers (string or symbol keys) ───────────────────────────────
    def fetch(payload, key)
      return nil unless payload.respond_to?(:[]) && !payload.is_a?(String)

      payload[key] || payload[key.to_sym]
    rescue TypeError
      nil
    end

    def token_id_value(card)
      (card["token_id"] || card[:token_id]).to_s.strip
    end
  end
end

Games::Registry.register("strength", Games::StrengthEngine)
