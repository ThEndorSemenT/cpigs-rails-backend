# Strength game — API & Action Cable contract (for the frontend)

`game_type: "strength"` · engine: `Games::StrengthEngine` · rules: `docs/GAME_RULES.md` in the frontend repo.
Timers (matchmaking window, move deadline) are in `docs/MATCHMAKING.md`. **3 rounds per session**, no replay.
The existing `"logic"` game is untouched.

## Rules implemented

1. **Selection** – each player locks 3 cards, **face down** (`select_cards`).
2. **Rounds** – after both locked, 3 rounds. Each round both players pick **one of the opponent's cards** by position
   (`guess_card { index }`), simultaneously. A player's n-th pick is their round-n pick. An `index` already picked by that
   player in an earlier round → `422`; so is picking again before the round resolved, or before both locked.
3. **Round comparison** – when both picked, the two cards are turned face up; the owner of the higher Burn Power card wins the round
   and **claims the other (lower) card**, which the loser owned (each player picks one of the opponent's cards, so you lose a card when it is lower than the one your opponent picked). Equal Burn Power → draw round (OPEN): no winner, no claim.
4. **Game** – most rounds won wins; equal rounds → draw (OPEN, `StrengthEngine#judge_game`): no winner/loser.
5. **Deadline** – each round has its own move deadline (`move_deadline_at` restarts when the cards lock and after every
   round). A player who misses it forfeits the remaining rounds: the opponent wins them (claiming nothing — OPEN) and
   the game resolves. If both missed, or the pick phase never started, the session just `expired`.

Cards are face down: **the opponent's token_ids and burn power are never sent before the round that reveals them**, and
then only the two picked cards of that round.

## HTTP

Auth: `Authorization: Bearer <token>`; simulation: `X-Simulation: on` (see `docs/SIMULATION.md`).

### `POST /api/v1/game_sessions/:id/moves` — `{ move_type, payload }`

| move_type | payload | notes |
|---|---|---|
| `select_cards` | `{ "cards": [{ "token_id": "123" }, {…}, {…}] }` | 3 distinct cards. The array order is your face-down layout: the opponent's `index` refers to it. `burn_power` is ignored if sent — the server reads it (contract / `simulated_nfts`). |
| `guess_card` | `{ "index": 0 }` | 0, 1 or 2: position of the opponent's card you pick this round. Only after both players locked; not an index you picked in an earlier round; once per round. |

`201 { move_id, sequence, resolution_triggered, result? }` — `resolution_triggered` is true when this move completed a round
(or the game). `result` (the `game_resolved` payload) is present only for the last move of a simulated session, which resolves
inline. Real sessions resolve rounds in a job: wait for `round_resolved` before picking again (an early pick is a `422`
"already picked this round") and for `game_resolved` at the end.

Errors: `422 { error }` (invalid payload, card not owned, no consent, pick too early, already submitted, deadline
passed, …) and `503 { error }` when cards could not be verified because the chain is unreachable → retry.

### `GET /api/v1/game_sessions/:id`

Everything from `docs/MATCHMAKING.md` plus:

```jsonc
"state": {
  "cards_locked": true,                     // both players locked → pick phase
  "round": 2,                               // current round, 1..3 (stays 3 once the game is over)
  "rounds_total": 3,
  "submitted_moves": ["select_cards"],      // mine: move types; "guess_card" once I picked THIS round
  "opponent_submitted": ["select_cards"],   // same for the opponent, types only, never payloads
  "my_cards": [{ "token_id": "…", "burn_power": 3 }, …],   // my original 3, my layout; null before I lock
  "my_pick": null,                          // index I picked THIS round, or null
  "picked_indexes": [2],                    // indexes I picked in earlier (resolved) rounds
  "rounds": [                               // resolved rounds, in order
    {
      "round": 1, "draw": false, "forfeited": false,
      "winner_wallet": "0x…",               // null on a draw
      "my_picked_card":    { "token_id": "…", "burn_power": 5 },  // the opponent's card I picked, now face up
      "their_picked_card": { "token_id": "…", "burn_power": 1 },  // my card they picked
      "claimed_token_id": "…",              // card that changed hands, null on a draw / forfeit
      "blockchain_status": "pending"
    }
  ]
},
"result": null                              // the game_resolved payload once all rounds are done
```

Cards carry no `image`: the backend does not know it (the frontend reads the metadata). A forfeited round has no
picked cards (`my_picked_card` / `their_picked_card` are `null`). A round counts as resolved once it appears in `rounds`
(or `round_resolved` arrives); for real sessions that is a moment after the second pick.

## Action Cable

`MatchmakingChannel` – unchanged (`docs/MATCHMAKING.md`).
`GameSessionChannel` – `subscribe { session_id }`. On subscribe it transmits
`{ type: "session_state", session: { id, game_type, status, is_vs_cpu, player1, player2, state, result } }`
(same `state`/`result` as the GET above), so a reconnecting client resumes at the right phase.

| type | payload | when |
|---|---|---|
| `move_received` | `{ player_wallet, move_type, resolution_triggered }` | any move. No card data. |
| `cards_locked` | `{ session_id }` | both players locked → show the pick phase (3 face-down cards per side) |
| `round_resolved` | see below | after every round, including the last |
| `game_resolved` | see below | after round 3 |
| `blockchain_status` | `{ session_id, round, status, tx_hash }` | settlement progress of one round's claimed card |
| `expired` | `{ type, reason }` | matchmaking / move deadline expiry |

### `round_resolved`

```jsonc
{
  "type": "round_resolved", "session_id": "…", "round": 1,
  "draw": false, "forfeited": false,
  "winner_wallet": "0x…",             // null on a draw
  "reveal": {                         // the two picked cards, turned face up ({} when forfeited)
    "player1": { "wallet": "0x…", "picked_index": 2, "picked_card": { "token_id": "…", "burn_power": 5 } },
    "player2": { "wallet": "0x…", "picked_index": 0, "picked_card": { "token_id": "…", "burn_power": 1 } }
  },
  "claimed_token_id": "…",            // the lower card, owned by the loser; null on a draw / forfeit
  "score": { "player1": 1, "player2": 0 }   // rounds won so far
}
```

`reveal.playerN.picked_card` is the **opponent's** card that playerN picked.

### `game_resolved`

```jsonc
{
  "type": "game_resolved", "session_id": "…",
  "draw": false,
  "reason": "most_rounds_won",        // most_rounds_won | tie
  "winner_wallet": "0x…",             // null on a draw
  "loser_wallet": "0x…",
  "rounds_won": { "0x…": 2, "0x…": 1 },
  "claimed": [ { "round": 1, "token_id": "…", "from_wallet": "0x…", "to_wallet": "0x…" } ],
  "blockchain_status": "awaiting_stakes",   // aggregate of the rounds' settlements (worst first)
  "tx_hash": null
}
```

The single-round `reveal` / `token_id_lost` / `token_id_to_add_power` fields are **gone** from Strength results (they still
exist for `"logic"`). `blockchain_status` (per round in `state.rounds[]` / `blockchain_status` events, aggregate here):
`pending` (about to be sent) · `awaiting_stakes` (OPEN rule) · `submitted` (tx broadcast) · `notified` (mined OK) ·
`failed` · `skipped` (draw / forfeit / simulation / nothing claimed).

## On-chain settlement (real sessions only)

One `GameRound` per round; each **claimed card** is settled by its own `Blockchain::NotifyResultJob`
(`gameResult(loser, winner, cardA, cardB, lost, power)`, `lost` = the claimed card; see `docs/game-result-contract.md`), right
after its round resolves. Retries transient RPC errors 5×; a revert (consent missing, loser no longer owns the card, wrong
wallet) marks that round `failed` without retrying. The receipt is polled every 15s (max ≈10 min). To re-run a `failed`
round see the comment at the top of the job (`perform_later(id, 0, "GameRound")`).

Simulated sessions never touch the chain: each claimed card is instead moved in `simulated_nfts` (`docs/SIMULATION.md`).

## Configuration (real mode)

| | |
|---|---|
| `ALCHEMY_POLYGON_RPC_URL` | Polygon RPC (also used by `/rpc/polygon`) |
| `CPIGS_CONTRACT_ADDRESS` | optional, defaults to `0xc03B2ed81Cfce282D5cd921D429262f7cca3651f` |
| `GAME_ADDRESS` | the contract's current `gameAddress`; signer must equal it |
| `credentials.game.wallet_private_key` | key of that wallet (`GAME_WALLET_PRIVATE_KEY` env as fallback) |

`bin/rails cpigs:chain_check` compares signer, `GAME_ADDRESS` and the contract's `GameAddressUpdated` events.

## Open items (not implemented; each isolated in one place)

1. **Equal Burn Power** in a round is undefined in the manual → draw round. `StrengthEngine#judge`.
2. **Equal rounds won** → draw game, nothing decided by tiebreak. `StrengthEngine#judge_game`.
3. **Forfeit**: the opponent wins the remaining rounds but claims nothing (no card was picked). `StrengthEngine#forfeit_outcome`.
4. **Stakes** (`token_id_to_add_power`): the claimed card is `token_id_lost`, but the manual does not say which card gets the
   +2 power. `Games::StakeSelection.call` is a stub; until defined, claimed cards of human games stay `awaiting_stakes`.
   `GameRound#apply_stakes!` validates (loser owns lost / winner owns power) and sends.
5. **Unlock:** a player must have burned ≥ 1 card to play Strength. Not enforced yet (needs the contract's burn-count getter).
6. **Tiers:** players are matched by total Burn Power tier (only "10–20" is given). Matchmaking does not tier yet.
7. **CPU games** are out of scope and not playable in rounds.
