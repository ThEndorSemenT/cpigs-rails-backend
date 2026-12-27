# Tech Debt

## Security

### ~~SIWE signature verification not implemented~~ ✅ Done
**Files:** `app/channels/application_cable/connection.rb`, `app/controllers/api/v1/auth/sessions_controller.rb`, `app/services/token_service.rb`

Resolved. The full SIWE flow is now implemented:
1. `POST /api/v1/auth/verify` accepts `{ message, signature }`, recovers the wallet via `Eth::Signature.personal_recover`, and verifies it matches the claimed address.
2. Nonce is single-use — `player.regenerate_nonce!` is called after each successful verification.
3. A stateless HMAC-signed bearer token is issued and required on all game endpoints (`Authorization: Bearer <token>`).
4. `ApplicationCable::Connection` verifies the token on WebSocket connect (via `Sec-WebSocket-Protocol` header or `?token=` query param) and rejects unauthenticated connections.
5. `display_name` column dropped from `players` table.

---

### Game wallet key must be in Rails credentials
**Files:** `app/services/blockchain/cpigs.rb`

`Blockchain::Cpigs` reads the `gameAddress` wallet key from `credentials.game.wallet_private_key`, with `GAME_WALLET_PRIVATE_KEY` as a fallback. Production should use credentials only (then drop the fallback).

```bash
rails credentials:edit          # requires a TTY — do this manually
# add:
# game:
#   wallet_private_key: 0x...
```

---

## Architecture

### Action Cable backed by Redis (Sidekiq's Redis)
Action Cable is currently enabled but has no explicit adapter configured, so it defaults to the async adapter (in-process, single-server only). In production it needs a Redis adapter to work across multiple Puma processes/nodes.

**Required work:** Add to `config/cable.yml`:
```yaml
production:
  adapter: redis
  url: <%= ENV.fetch("REDIS_URL") %>
  channel_prefix: cpigs_production
```
The same Redis instance used by Sidekiq can be reused.

---

### CPU vs-CPU move resolution is incomplete
**Files:** `app/jobs/matchmaking/cpu_fallback_job.rb`, `app/games/games/logic_engine.rb`

CPU moves are stored in `game_session.metadata["cpu_moves"]` but `Games::SubmitMove` never reads them. When `all_moves_submitted?` is called on a vs-CPU session it only checks `player1`'s moves — the engine's `player2_or_cpu` returns `nil` for vs-CPU games, and `resolve!` then calls `score_for(nil, player1)` → `move_payload(nil, …)` → `nil.id` raises `NoMethodError`. The CPU cards are also `cpu_card_N` placeholders with random `burn_power`.

**Mitigated:** `Matchmaking::HandleTimeout` no longer starts vs-CPU sessions, because no engine answers `plays_vs_cpu?`; the search expires instead. Return `true` from an engine once its CPU games can be resolved.

**Required work / planned direction (see `docs/SIMULATION.md`, "Bot player"):** do *not* patch the `nil` CPU path. Make the CPU a real `Player` (`BOT_WALLET_ADDRESS`) holding cards in `simulated_nfts`, set it as `player2`, and have the fallback job submit its moves through `Games::SubmitMove`. Then `player2_or_cpu`, `cpu_moves` and `generate_cpu_cards` can be deleted.

---

### Simulation mode follow-ups
Not done in the simulation ticket (`docs/SIMULATION.md`):
- `simulated_nfts.status` is never updated after a game (`locked` / `lost` are unused); cards are not consumed or leveled.
- Card selection checks ownership, `available` status and stored `burn_power`, but there is no per-session locking of cards.
- The catalog `config/simulation/collections/cpigs-collection-879234287.yml` holds placeholder tokens, not the real collection.

---

### `tokenIdLost` / `tokenIdToAddPower` mapping is a placeholder
**File:** `app/jobs/blockchain/notify_result_job.rb`

Per the upstream docs (`GAME_INTEGRATION_PLAN.md`): _"The exact mapping may be refined once the external API contract is finalised."_ Currently both `tokenIdLost` and `tokenIdCardB` point to the loser's first card, and `tokenIdToAddPower` and `tokenIdCardA` point to the winner's first card. This may not match what the Polygon contract actually expects.

---

### No rate limiting on game endpoints
There is no per-wallet or per-IP rate limiting on matchmaking or move submission. A bad actor could flood the matchmaking queue or replay moves.

**Required work:** Add `rack-attack` and define throttles for `/api/v1/matchmaking` and `/api/v1/game_sessions/:id/moves`.

---

### `blueprinter` gem added but not yet used
The gem is in the Gemfile but no blueprints have been created. Controller `render json:` calls are hand-rolled. Consider extracting serialisers once the API surface stabilises.

---

## Migrations / Schema

### Foreign key constraints missing from game tables
The migrations add indexes but not `foreign_key` constraints for `player1_id`, `player2_id`, `winner_id`, etc. on `game_sessions`, and `player_id`/`game_session_id` on `moves` and `game_results`. Orphaned rows are possible if players or sessions are deleted without going through the model's `dependent:` callbacks.

---

## Testing

### Partial test coverage for game code
The following specs have been added:
- `spec/services/matchmaking/join_game_spec.rb` ✅

Still missing:
- `spec/models/game_session_spec.rb`
- `spec/models/player_spec.rb`
- `spec/games/logic_engine_spec.rb`
- `spec/services/games/submit_move_spec.rb`

### Test database isolation
`use_transactional_fixtures` is enabled, but `GameSession.find_or_create_for_matchmaking` uses a
`FOR UPDATE SKIP LOCKED` sub-transaction. If stale rows are left in the test DB (e.g. from manual
`rails runner` calls or a failed test run), subsequent specs will match against them and fail.
Run `bin/rails db:truncate_all RAILS_ENV=test` (or re-create the test DB) to recover.

### `Games::Registry` populated lazily at request time
`logic_engine.rb` registers itself via a side-effect (`Games::Registry.register`) that only runs
when the file is loaded. Nothing in the request path references `Games::LogicEngine` directly, so
Zeitwerk never loads it on its own in development (`eager_load = false`).

The fix (in `app/games/games/registry.rb`) is a `load_engines` guard that `require`s all
`*_engine.rb` files on first call to `game_types` or `engine_for`. This works at request time when
the autoloader is ready. An initializer-based fix breaks boot because autoloading is not available
during initializers in Rails 8 / Zeitwerk.

**Required work when adding a new engine:** drop a `*_engine.rb` file in `app/games/games/`; the
glob in `load_engines` will pick it up automatically.
