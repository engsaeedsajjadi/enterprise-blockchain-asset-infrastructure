# API documentation — `/api/v1`

The API is a read-only JSON-RPC adapter. It never signs or submits transactions. Values come directly from the configured BNB RPC endpoint, not PostgreSQL. Routes use no-store semantics and return explicit setup/provider errors. RPC URLs are never returned to clients.

## `GET /api/v1/networks`

Returns supported BSC chain IDs, public explorer metadata and booleans indicating whether server RPC/token/Safe configuration is present. It never returns endpoints or secrets. Mainnet-write status is reported only as a policy boolean.

## `GET /api/v1/dashboard?network=bsc-testnet[&address=0x…]`

Supported `network`: `bsc-testnet`, `bsc-mainnet`. Optional `address` must be a valid EVM address. The handler checks `eth_chainId`, then returns the observed block and chain time and:

- `token`: name, symbol, decimals, fixed `totalSupply`, `maxSupply` (the 10B limit), and the connected wallet's balance;
- `treasury`: Safe address, token, reserve-asset and native balances, threshold and owner count;
- `reserve`: vault, reserve asset and symbol, locked balance, declared minimum, whether it is met, backing per token, release time (from `ReserveVault.report()`);
- `liquidity`: pair, lock, LP supply, LP locked and share in basis points, release time, pool reserves;
- up to 12 `Transfer` logs within a bounded recent-block window. The response declares the lookback; it is not a full transaction index.

Addresses come from `BSC_<NET>_TOKEN_ADDRESS`, `_TREASURY_ADDRESS`, `_RESERVE_VAULT_ADDRESS`, `_LIQUIDITY_LOCK_ADDRESS`, or by default from `deployments/<chainId>/`. All amounts are base-unit integers as strings.

Typical states: `unconfigured` (RPC/token address missing), `rpc-only` (RPC connected, contract not configured), `ready`, `chain-mismatch`, `contract-unavailable`, `degraded`. Unavailable values are `null`/omitted, never silently zero.

## `GET /api/v1/transactions?network=bsc-testnet`

Returns the same bounded recent token-transfer sample with transaction hashes and block numbers, or a clear error when configuration/log queries are unavailable. It is not an all-transactions query, holder index, finality guarantee or replacement for BscScan.

## Error behavior

- `400`: unsupported network or invalid address/query.
- `502`: configured RPC/provider unavailable or upstream read failed.
- `200` with explicit status: required chain/token settings are not yet present or the RPC reports a different chain.
- Responses include no environment values or raw upstream credentials.

## Source and limits

The dashboard calls `eth_chainId`, block/state reads and a recent `Transfer` log range. Public RPC providers impose range/rate/response limits. Production completeness requires a dedicated indexer, finality policy, cursor persistence, idempotency, reorg rollback, backfill, freshness monitoring and reconciliation against the chain. Do not use this bounded read route as a complete accounting ledger.

No transfer, approval or Safe proposal API is provided; users sign token actions in their wallet and manage treasury transactions in Safe. The token has no mint, burn or role functions to expose.
