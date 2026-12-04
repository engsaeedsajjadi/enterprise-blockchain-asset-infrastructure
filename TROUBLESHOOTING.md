# Troubleshooting

| Symptom | Likely cause | Safe diagnostic |
|---|---|---|
| Dashboard says configuration required | Server-side RPC/token/Safe address is absent | Check environment variable names and restart the server; never paste a private key into the UI |
| Chain mismatch | RPC URL points to a different chain than the selected key | Query `eth_chainId`, correct the server configuration and compare with official BNB values |
| Contract unavailable | Wrong address, no bytecode, unsupported ABI or provider issue | Check `eth_getCode`, explorer chain/address and deployment manifest; do not treat it as zero supply |
| Wallet cannot switch network | Wallet has not added the chain or rejected the request | Add BSC using official BNB docs, switch manually and reconnect; no private key is required |
| Write is disabled on mainnet | `ALLOW_MAINNET_WRITES` is false, or no contract/wallet/role is configured | This is the default safety posture. Do not enable without written owner approval |
| Mint reverts | Wallet lacks `MINTER_ROLE`, token is paused, amount exceeds cap, or recipient invalid | Inspect current chain, `hasRole`, `paused`, cap and receipt; use a Safe proposal to change roles if approved |
| Transfer/burn reverts | Wrong chain, insufficient balance/allowance, pause, invalid address or bad base-unit amount | Review wallet confirmation and contract revert; amount input uses display units, not raw wei |
| No recent transfers | No events within the bounded block window or upstream `eth_getLogs` limits | Check the declared lookback and BscScan; this route is not a full indexer |
| RPC works but dashboard is stale | Provider lag, polling delay or browser/network issue | Compare returned block number with independent RPC/explorer; reload and inspect provider health |
| Safe balance differs from portfolio expectation | Wrong chain/address, unindexed asset, pending transaction or unsupported token | Verify directly in Safe/explorer; no USD pricing or complete asset discovery is implied |

Do not “fix” a chain mismatch by weakening the check or switching to a different chain implicitly. Do not send real funds to an unverified address.
