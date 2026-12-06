# Troubleshooting

| Symptom | Likely cause | Safe diagnostic |
|---|---|---|
| Dashboard says configuration required | Server-side RPC/token/Safe address is absent | Check environment variable names and restart the server; never paste a private key into the UI |
| Chain mismatch | RPC URL points to a different chain than the selected key | Query `eth_chainId`, correct the server configuration and compare with official BNB values |
| Contract unavailable | Wrong address, no bytecode, unsupported ABI or provider issue | Check `eth_getCode`, explorer chain/address and deployment manifest; do not treat it as zero supply |
| Wallet cannot switch network | Wallet has not added the chain or rejected the request | Add BSC using official BNB docs, switch manually and reconnect; no private key is required |
| Write is disabled on mainnet | `ALLOW_MAINNET_WRITES` is false, or no contract/wallet/role is configured | This is the default safety posture. Do not enable without written owner approval |
| Transfer reverts | Wrong chain, insufficient balance or allowance, invalid address | Review the wallet confirmation and the revert reason; amounts are entered in display units, not raw wei. The token has no pause or fee, so those are never the cause |
| Script stops with `NoSafeOwnersConfigured` | `safes.owners` in the config is empty | Add the five owner addresses (or run `script/deploy-testnet.sh`, which creates them) |
| Script stops with `MainnetNotConfirmed` | Chain 56 without `CONFIRM_MAINNET` | Intended. Set it only after the client approved the mainnet config |
| Script stops with `CodeHashMismatch` | The Safe contracts at the canonical addresses are not the official v1.4.1 code (or wrong chain) | Check the RPC chain ID; do not continue |
| `DeploySystem` stops with `PoolAlreadyHasLiquidity` | Someone added liquidity to the pair first | Do not continue with this token; deploy again so a fresh token address is used |
| `VerifyContracts` fails with `LiquidityUnlocked` or `ReserveUnlocked` | A lock passed its release time | Expected after 12 months; decide what the treasury does with the released funds |
| Bot prints alerts instead of sending them | `TELEGRAM_BOT_TOKEN`/`TELEGRAM_CHAT_ID` not set | Set both (see `OPERATIONS_GUIDE.md`) |
| Bot warns "cannot read the blockchain" | RPC down or rate-limited | Use another RPC; the bot resumes from its checkpoint without skipping blocks |
| Trust Wallet link opens the wrong network | The coin id in the link | Switch to BNB Smart Chain inside Trust Wallet; the dashboard also asks the wallet to switch |
| No recent transfers | No events within the bounded block window or upstream `eth_getLogs` limits | Check the declared lookback and BscScan; this route is not a full indexer |
| RPC works but dashboard is stale | Provider lag, polling delay or browser/network issue | Compare returned block number with independent RPC/explorer; reload and inspect provider health |
| Safe balance differs from portfolio expectation | Wrong chain/address, unindexed asset, pending transaction or unsupported token | Verify directly in Safe/explorer; no USD pricing or complete asset discovery is implied |

Do not “fix” a chain mismatch by weakening the check or switching to a different chain implicitly. Do not send real funds to an unverified address.
