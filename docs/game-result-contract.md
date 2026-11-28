# Game result handling in the CPigs NFT contract

Contract: `CPigs` (ERC-721), Polygon mainnet, `0xc03B2ed81Cfce282D5cd921D429262f7cca3651f`
(`NEXT_PUBLIC_TRACKED_NFT_ADDRESS`). Verified source: `contracts/7000-porcos.sol`, Solidity 0.8.33, via Sourcify.

## Where the winner is decided

Not on-chain. The contract trusts one address, `gameAddress`, to report results. It is set by the owner with `setGameAddress(address)` and checked by the `onlyGame` modifier. The winner is calculated by whatever controls that address (the game backend).

`gameAddress` is `private`, and the ABI has no getter. Find it from the `GameAddressUpdated(old, new)` events.

## gameResult

```
gameResult(address loser, address winner, uint256 tokenIdCardA, uint256 tokenIdCardB,
           uint256 tokenIdLost, uint256 tokenIdToAddPower)   // onlyGame
```

1. `forceTransferByGame(loser, winner, tokenIdLost)`: transfers the loser's card to the winner.
   - Requires `ownerOf(tokenIdLost) == loser`.
   - Requires `hasValidGameConsent(loser)`. If not, the whole call reverts.
2. `_incrementedBurnPower[tokenIdToAddPower] += 2`.
3. Emits `GameResultApplied(...)`.

`tokenIdCardA` and `tokenIdCardB` are only emitted, not checked.

## Consent

- `grantGameConsent()`: valid for 24 hours (`GAME_CONSENT_WINDOW`).
- `revokeGameConsent()`: clears consent.
- `hasValidGameConsent(player)`: `gameConsentUntil[player] >= block.timestamp`.

## Burn power

`getBurnPower(id) = _baseBurnPower(sin) + _incrementedBurnPower[id]`

| Sin | Base |
|---|---|
| Pride (0) | 1 |
| Envy (1), Sloth (2) | 3 |
| Wrath (3), Lust (4) | 6 |
| Greed (5), Gluttony (6) | 9 |

- `setSinOnce(id, sin)` and `setSinOnceBatch`: game-only, write once per token.
- `gameResult` adds +2 to the winner's chosen card.

## Burning

- `burn(tokenId)`: owner only. Clears the token's sin and burn power, increments the owner's burn count, emits `TokenBurned`.
- The game cannot burn tokens. `gameBurn` exists but is internal and unused.

## Gaps

- `gameResult` checks that `tokenIdToAddPower` exists, but not that the winner owns it.
- `winner` is not checked against the match players. The game backend is trusted.
- Players lose the card by transfer, not burn.

## Integration requirements

- The game backend's wallet must be the current `gameAddress`. Otherwise `gameResult` reverts with "Not authorized: game".
- The loser must have called `grantGameConsent()` within the last 24 hours. Otherwise the whole result reverts, including the burn-power bonus.
- `NFT_MINT_PLAN.md` lists only mint and view functions for this contract. The full set is above.

## Open items

- Confirm the current `gameAddress` from the `GameAddressUpdated` events on Polygonscan.
- Confirm the backend wallet matches that address.
- Decide whether `gameResult` should check winner ownership.

## Backend implementation (cpigs-news-bot)

Implemented in `Blockchain::Cpigs` + `Blockchain::NotifyResultJob` (details and payloads: `docs/GAME_API.md`).

- The job signs and sends `gameResult(loser, winner, tokenIdCardA, tokenIdCardB, tokenIdLost, tokenIdToAddPower)`
  from the wallet in `credentials.game.wallet_private_key`. The signed tx is persisted before it is
  broadcast, so retries never send a second one. The call is dry-run (`eth_estimateGas`) first, so a revert
  (no consent, loser no longer owns the card, not `gameAddress`) fails the result without spending gas.
- `tokenIdCardA`/`tokenIdCardB` are only emitted, never checked: the backend sends A = `tokenIdToAddPower`
  (winner's card) and B = `tokenIdLost` (loser's card). Change in `NotifyResultJob#submit!` if the team wants otherwise.
- Never sent: draws, simulation, nil winner/loser (`blockchain_status: skipped`).
- **Verifying the wallet:** set `GAME_ADDRESS` to the current `gameAddress` and run `rake cpigs:chain_check`
  (prints the signer, `GAME_ADDRESS` and the last `GameAddressUpdated` event). The job refuses to send
  unless signer == `GAME_ADDRESS`. This is still a manual step: the two open items above remain **open until an
  operator runs the check against production**.
- Winner-ownership gap in the contract: the backend compensates by taking both cards only from the cards
  verified at lock time (`Cards::Verifier`: `ownerOf` per card); `Games::StakeSelection.valid?` enforces
  loser-owns-lost / winner-owns-power.
- OPEN (product): how `tokenIdLost` / `tokenIdToAddPower` are chosen. Until defined, decisive human games end
  as `blockchain_status: awaiting_stakes` and nothing is sent.
