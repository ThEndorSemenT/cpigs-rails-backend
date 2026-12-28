# Strength game — API & Action Cable contract (for the frontend)

`game_type: "strength"` · engine: `Games::StrengthEngine` · rules: `docs/GAME_RULES.md` in the frontend repo.
Timers (matchmaking window, move deadline) are in `docs/MATCHMAKING.md`. Single round per session, no replay.
The existing `"logic"` game is untouched.

## Rules implemented

1. **Selection** – each player locks 3 cards, **face down** (`select_cards`).
2. **Picking** – each player picks **one of the opponent's cards** by position (`guess_card { index }`). Only possible
   once **both** players locked their cards.
3. **Comparison** – both picked cards are turned face up at once; the owner of the higher Burn Power card wins and takes the lower one (the card they picked) — you lose your card if it is lower than the one your opponent picked.
   Equal Burn Power → **draw** (OPEN, see below): no winner/loser, nothing on-chain, `blockchain_status: "skipped"`.

Cards are face down: **the opponent's token_ids and burn power are never sent before `game_resolved`**, and then only
the two picked cards.

## HTTP

Auth: `Authorization: Bearer <token>`; simulation: `X-Simulation: on` (see `docs/SIMULATION.md`).

### `POST /api/v1/game_sessions/:id/moves` — `{ move_type, payload }`

| move_type | payload | notes |
|---|---|---|
| `select_cards` | `{ "cards": [{ "token_id": "123" }, {…}, {…}] }` | 3 distinct cards. The array order is your face-down layout: the opponent's `index` refers to it. `burn_power` is ignored if sent — the server reads it (contract / `simulated_nfts`). |
| `guess_card` | `{ "index": 0 }` | 0, 1 or 2: position of the opponent's card you pick. Only after both players locked. |

`201 { move_id, sequence, resolution_triggered, result? }` — `result` (the `game_resolved` payload) is present only when
your move is the last one of a simulated session, which resolves inline. Otherwise wait for the `game_resolved` event:
real sessions resolve in a job, and the other player (the bot too) may move after you.

Errors: `422 { error }` (invalid payload, card not owned, no consent, pick too early, already submitted, deadline
passed, …) and `503 { error }` when cards could not be verified because the chain is unreachable → retry.

### `GET /api/v1/game_sessions/:id`

Everything from `docs/MATCHMAKING.md` plus:

```jsonc
"state": {
  "cards_locked": false,                    // both players locked → pick phase
  "submitted_moves": ["select_cards"],      // mine
  "opponent_submitted": [],                 // move types only, never payloads
  "my_cards": [{ "token_id": "…", "burn_power": 3 }, …],   // my own cards, in my layout; null before I lock
  "my_pick": null                           // index I picked, or null
},
"result": null                              // the game_resolved payload once resolved
```

## Action Cable

`MatchmakingChannel` – unchanged (`docs/MATCHMAKING.md`).
`GameSessionChannel` – `subscribe { session_id }`. On subscribe it transmits
`{ type: "session_state", session: { id, game_type, status, is_vs_cpu, player1, player2, state, result } }`
(same `state`/`result` as the GET above), so a reconnecting client resumes at the right phase.

| type | payload | when |
|---|---|---|
| `move_received` | `{ player_wallet, move_type, resolution_triggered }` | any move. No card data. |
| `cards_locked` | `{ session_id }` | both players locked → show the pick phase (3 face-down cards per side) |
| `game_resolved` | see below | resolution done |
| `blockchain_status` | `{ session_id, status, tx_hash }` | on-chain settlement progress |
| `expired` | `{ type, reason }` | matchmaking / move deadline expiry |

### `game_resolved`

```jsonc
{
  "type": "game_resolved", "session_id": "…",
  "draw": false,
  "reason": "higher_burn_power",      // higher_burn_power | tie
  "winner_wallet": "0x…",             // null on a draw
  "loser_wallet": "0x…",              // null on a draw
  "reveal": {                         // the two picked cards, turned face up
    "player1": { "wallet": "0x…", "picked_index": 2, "picked_card": { "token_id": "…", "burn_power": 5 } },
    "player2": { "wallet": "0x…", "picked_index": 0, "picked_card": { "token_id": "…", "burn_power": 1 } }
  },
  "token_id_lost": null,              // OPEN — null until the stake rule exists
  "token_id_to_add_power": null,
  "blockchain_status": "awaiting_stakes",
  "tx_hash": null
}
```

`reveal.playerN.picked_card` is the **opponent's** card that playerN picked. `blockchain_status`: `pending` (about to be
sent) · `awaiting_stakes` (OPEN rule) · `submitted` (tx broadcast, `tx_hash` set) · `notified` (mined OK) · `failed` ·
`skipped` (draw / simulation). Follow-ups arrive as `blockchain_status` events.
Simulated sessions never touch the chain: the winner's picked card is instead moved in `simulated_nfts` (`docs/SIMULATION.md`).

## On-chain settlement (real sessions only)

`Blockchain::NotifyResultJob` → `gameResult(loser, winner, cardA, cardB, lost, power)` from the `gameAddress` wallet
(see `docs/game-result-contract.md`). Retries transient RPC errors 5×; a revert (consent missing, loser no longer
owns the card, wrong wallet) marks `failed` without retrying. The receipt is polled every 15s (max ≈10 min).
To re-run a `failed` result after fixing the cause see the comment at the top of the job.

## Configuration (real mode)

| | |
|---|---|
| `ALCHEMY_POLYGON_RPC_URL` | Polygon RPC (also used by `/rpc/polygon`) |
| `CPIGS_CONTRACT_ADDRESS` | optional, defaults to `0xc03B2ed81Cfce282D5cd921D429262f7cca3651f` |
| `GAME_ADDRESS` | the contract's current `gameAddress`; signer must equal it |
| `credentials.game.wallet_private_key` | key of that wallet (`GAME_WALLET_PRIVATE_KEY` env as fallback) |

`bin/rails cpigs:chain_check` compares signer, `GAME_ADDRESS` and the contract's `GameAddressUpdated` events.

## Open items (not implemented; each isolated in one place)

1. **Equal Burn Power** is undefined in the manual → draw. `StrengthEngine#judge`.
2. **Stakes** (`token_id_lost`, `token_id_to_add_power`): the manual says the winner claims the opponent's defeated
   card(s) but not which card gets the +2 power. `Games::StakeSelection.call` is a stub; until defined, decisive human
   games end as `awaiting_stakes`. `GameResult#apply_stakes!` validates (loser owns lost / winner owns power) and sends.
3. **Unlock:** a player must have burned ≥ 1 card to play Strength. Not enforced yet (needs the contract's burn-count getter).
4. **Tiers:** players are matched by total Burn Power tier (only "10–20" is given). Matchmaking does not tier yet.
5. **CPU games** are out of scope for now and untouched.
