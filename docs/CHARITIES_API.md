# Charities API

Associations/causes that receive the proceeds of burned NFTs. Managed in the back-office (`/admin/charities`); only **approved** ones are public.

## `GET /api/v1/charities`

No auth. Ordered highlighted first, then by name.

```jsonc
{
  "specimen": true,           // true when simulation is allowed on the server (`SIMULATION_ALLOWED=true`, i.e. staging) → UI must label the data "specimen"
  "charities": [
    {
      "id": 1,
      "name": "Associação Exemplo",
      "sector": "Animal welfare",          // nullable
      "description": "Project and why we support it", // nullable
      "address": "Rua X, 1, Lisboa",       // postal address, nullable
      "wallet_address": "0xabc…",           // lowercase; the FE builds explorer links from it
      "highlighted": true                   // show on the homepage
    }
  ]
}
```

Private fields (`contact`, `contact_person`) are admin-only and never returned.

## Design decisions

- **No `total_donated` column**: derive it on-chain (sum of transfers to `wallet_address`); a stored number would go stale. If the FE can't do this cheaply, add a cached column later.
- **No `polygonscan_url` column**: the backend stays out of web3 presentation; the frontend builds the explorer link from `wallet_address` and its own chain config.
- `approved` gates visibility; `highlighted` is a homepage flag.

## Config

No dedicated setting: `specimen` mirrors `Simulation.allowed?` (`SIMULATION_ALLOWED`, see `docs/SIMULATION.md`). Keep it off in production.
