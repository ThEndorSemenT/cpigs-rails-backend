# "Strength" game (see docs/GAME_RULES.md in the frontend repo) — single round:
#
#   1. Selection  select_cards: each player locks 3 cards, FACE DOWN.
#                 { cards: [{ token_id: "123" }, x3] }
#                 A client-sent burn_power is ignored: the server reads it (Cards::Verifier).
#   2. Picking    guess_card: each player picks ONE of the opponent's cards (their position).
#                 { index: 0|1|2 }   — index into the opponent's `select_cards` array.
#                 Only allowed once BOTH players have locked their cards.
#   3. Comparison both picked cards are turned face up at once; the owner of the higher Burn Power card wins
#                 and takes the lower one (the card they picked). You lose your card if it is lower than the
#                 one your opponent picked.
#
# Cards are face down until the comparison: nothing about the opponent's cards (token_ids,
# burn power) is exposed before resolution — see #public_state.
#
# NOT in this engine yet (see docs/GAME_API.md "Open items"): the burn-1-card unlock, matching by
# total Burn Power tiers, and the CPU path (cpu_moves/player2_or_cpu are kept as they were).
module Games
  class StrengthEngine < BaseEngine
    MOVE_SELECT_CARDS   = "select_cards"
    MOVE_GUESS_CARD     = "guess_card"
    REQUIRED_CARD_COUNT = 3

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

    def all_moves_submitted?
      active_players.all? do |player|
        move_payload(player, MOVE_SELECT_CARDS).present? && move_payload(player, MOVE_GUESS_CARD).present?
      end
    end

    # → { winner:, loser:, draw:, reason:, reveal: }
    def resolve!
      opponent = player2_or_cpu
      # pick1 is player2's card and pick2 is player1's: the owner of the higher card wins (seats swapped
      # for #judge), and takes the lower card, i.e. the one the winner picked.
      pick1 = picked_card(player1, opponent)
      pick2 = picked_card(opponent, player1)
      winner_seat, reason = judge(pick2["burn_power"], pick1["burn_power"])

      {
        winner: winner_seat == :player1 ? player1 : (winner_seat == :player2 ? opponent : nil),
        loser:  winner_seat == :player1 ? opponent : (winner_seat == :player2 ? player1 : nil),
        draw:   winner_seat.nil?,
        reason: reason,
        # Only the two picked cards are turned face up; the rest of both hands stays hidden.
        reveal: {
          "player1" => seat_reveal(player1, pick1, guess_index(player1)),
          "player2" => seat_reveal(opponent, pick2, guess_index(opponent))
        }
      }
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

    # Safe to send to a client: the viewer's own cards, and only *that* the opponent locked /
    # moved. Never the opponent's token_ids or burn power (their cards are face down).
    def public_state(viewer)
      opponent = viewer && (viewer == player1 ? player2_or_cpu : player1)
      {
        cards_locked:       cards_locked?,
        submitted_moves:    viewer ? submitted_types(viewer) : [],
        opponent_submitted: opponent ? submitted_types(opponent) : [],
        my_cards:           viewer ? (move_payload(viewer, MOVE_SELECT_CARDS)&.dig("cards")) : nil,
        my_pick:            viewer ? guess_index(viewer) : nil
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
    # (no winner/loser, nothing on-chain) until the team decides. Only place that encodes it.
    def judge(power1, power2)
      if    power1 > power2 then [:player1, "higher_burn_power"]
      elsif power2 > power1 then [:player2, "higher_burn_power"]
      else                       [nil, "tie"]
      end
    end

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

      nil
    end

    # ── Data access ───────────────────────────────────────────────────────────
    def active_players  = [player1, player2_or_cpu].compact
    def player2_or_cpu  = session.is_vs_cpu ? nil : player2

    def guess_index(player)
      move_payload(player, MOVE_GUESS_CARD)&.dig("index")
    end

    # The opponent's card that `guesser` picked.
    def picked_card(guesser, opponent)
      cards = move_payload(opponent, MOVE_SELECT_CARDS)["cards"]
      cards[guess_index(guesser).to_i]
    end

    def seat_reveal(player, card, index)
      { "wallet" => player&.wallet_address, "picked_index" => index,
        "picked_card" => { "token_id" => card["token_id"].to_s, "burn_power" => card["burn_power"].to_i } }
    end

    def submitted_types(player)
      session.moves.for_player(player).order(:sequence).pluck(:move_type)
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
