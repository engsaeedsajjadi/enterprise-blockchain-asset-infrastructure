# Testing

```bash
forge test                  # Solidity: unit, fuzz, invariant, integration
npm run test:monitor        # monitoring bot
script/rehearse-local.sh    # deployment and bot end to end on a local chain
npm run typecheck && npm run lint && npm run build
```

All of these run in CI (`.github/workflows/ci.yml`), together with `forge fmt --check` and Slither.

## Solidity (71 tests)

| Suite | Covers |
| --- | --- |
| `test/unit/FixedSupplyToken.t.sol` | Metadata, fixed supply and distribution; exact 10B limit and one unit above it; fuzzed limit; constructor rejections; no mint/burn/pause/owner/fee functions; fuzzed zero-fee `transfer` and `transferFrom` |
| `test/unit/Locks.t.sol` | Constructor validation (zero addresses, past or millisecond release times); fuzzed "cannot release early"; release only to the beneficiary; sweep rules; reserve report for 500 USDT against 10B tokens (5e10 base units per token); minimum flag |
| `test/invariant/FixedSupplyAndLocks.invariant.t.sol` | Over 128,000 random calls each: total supply never changes, balances always sum to supply, reserve only grows before release |
| `test/integration/TreasurySafe.t.sol` | Official Safe v1.4.1 bytecode: 3-of-5 creation, policy rejections (threshold, duplicates, contract owners, mainnet without confirmation, unknown chain, tampered factory), 3 signatures move funds, 2 do not (`GS020`), non-owner (`GS026`), replay rejected |
| `test/integration/System.t.sol` | Official Safe plus a real V2 AMM at the PancakeSwap testnet addresses: full deployment; pool amounts; all LP locked, nobody holds LP; no release for 12 months; LP and reserve go only to the treasury; real trade with no token fee; treasury needs 3 of 5; deploy-time rejections; `VerifyContracts` passes and fails on lowered threshold, unlocked liquidity, wrong code, wrong pair |
| `test/DeployConfig.t.sol` | Config defaults for testnet and mainnet, mainnet confirmation, missing owners and manifests |

Safe fixtures (`test/fixtures/safe-v1.4.1/`) are the official npm build artifacts; their code hashes are checked against the official deployment hashes in the tests. AMM fixtures (`test/fixtures/uniswap-v2/`) are Uniswap V2's official npm artifacts, the code PancakeSwap V2 forked.

## Monitoring bot (20 tests)

`monitor/test/rules.test.ts`: every rule, including treasury outflows, large sells, liquidity add vs sell, pool drops for either token order, lock releases, Safe governance events, reserve and LP decreases, supply and code changes, unlock warnings once a day, and the daily summary. `monitor/test/notify.test.ts`: HTML escaping, Telegram request, rate-limit retry, failure without leaking the bot token, state round-trip.

## End to end

`script/rehearse-local.sh` deploys everything with the real scripts on a local chain, runs `VerifyContracts`, then runs the bot against a recording stand-in for Telegram while sending tokens out of the treasury and selling into the pool, and checks that the right alerts arrive.

## Not yet tested

- Deployment on BSC Testnet itself (needs owner keys and test BNB; `script/deploy-testnet.sh` is ready).
- The Trust Wallet `open_url` deep link on a phone. The link format is from Trust Wallet's developer material; the BNB Smart Chain coin id `20000714` should be confirmed on a device.
- Dashboard wallet flows with real wallets (send, approve, add token).

## Evidence for this branch

`forge 1.5.1`, `solc 0.8.24`: 71 passed, 0 failed. Monitor: 20 passed. Slither 0.11.6 `--fail-low`: 0 findings. Rehearsal: deployment, verification and bot alerts all passed. Dashboard checked against the rehearsal chain on desktop and mobile with no console errors and no horizontal overflow.
