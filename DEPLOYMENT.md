# Deployment

Always BSC Testnet first. Mainnet only after a successful testnet run, the client's written approval of every config value, and with `CONFIRM_MAINNET=I-UNDERSTAND-THIS-IS-MAINNET` set by the operator.

## Settings

`config/bsc-testnet.json` (chain 97) and `config/bsc-mainnet.json` (chain 56). Current values are **placeholders** until the client decides.

| Setting | Default | Meaning |
| --- | --- | --- |
| `token.name` / `token.symbol` | `DOLR` / `DOLR` | Fixed at deployment |
| `token.totalSupplyTokens` | 10000000000 | Whole tokens; the contract rejects more than 10 billion |
| `safes.threshold` / `safes.owners` | 3 / empty | Treasury Safe; five owners expected. Empty owners stop the scripts with `NoSafeOwnersConfigured` |
| `reserveAsset` | testnet: empty → deploys "Test USD (testnet only)"; mainnet: USDT `0x55d3…7955` | Mainnet must be real USDT; the script enforces it |
| `reserve.minimumUnits` / `depositUnits` / `lockDays` | 500 / 500 / 365 | Reserve declared minimum, amount deposited, lock length |
| `liquidity.tokenAmountTokens` / `reserveAssetAmountUnits` / `lockDays` | 2000000000 / 100 / 365 | Pool amounts (they set the starting price) and LP lock length |

Name, symbol, supply and lock lengths cannot be changed after deployment; on testnet, change the config and deploy again.

## One command on your own computer (testnet)

Requires Foundry, Node.js and Git Bash on Windows (Foundry does not run in PowerShell or CMD).

```bash
npm ci
bash script/deploy-testnet.sh                       # optional: ETHERSCAN_API_KEY=... for BscScan verification
```

It asks once for a keystore password, then:

1. Creates (once) six encrypted keystores in `~/.foundry/keystores`: `dat-testnet-deployer` and `dat-testnet-owner-1` to `-5`. Keys stay on that computer.
2. Writes the five owner addresses into the config if it has none.
3. Shows the deployer address and waits for at least 0.05 tBNB from the [BNB Chain testnet faucet](https://www.bnbchain.org/en/testnet-faucet) (the faucet needs a human).
4. Deploys the treasury Safe, then token, pool, liquidity lock and reserve, skipping steps already recorded in `deployments/97/`.
5. Runs `VerifyContracts`, and verifies sources on BscScan when `ETHERSCAN_API_KEY` is set.

Total gas is about 5.5 million. Holding all five owner keys on one computer is acceptable **only** for a testnet trial.

## Step by step

```bash
export RPC=<BSC RPC URL>      # cast chain-id --rpc-url $RPC → 97 (testnet) or 56 (mainnet)
export SIGNER="--ledger"      # or --account <keystore name>

SAFE_LABEL=treasury forge script script/DeployTreasury.s.sol --rpc-url $RPC $SIGNER --broadcast
forge script script/DeploySystem.s.sol --rpc-url $RPC $SIGNER --sender <deployer address> --broadcast
forge script script/VerifyContracts.s.sol --rpc-url $RPC
```

Leave out `--broadcast` to simulate first. Simulations write nothing.

`DeploySystem` needs the deployer to hold the pool's USDT plus the reserve deposit (default 600) when a real reserve asset is configured. It checks afterwards that the deployer holds no tokens and no LP, that all LP except the pool's permanent minimum is in the lock, and that the reserve meets its minimum.

### BscScan source verification

```bash
forge verify-contract <address> contracts/token/FixedSupplyToken.sol:FixedSupplyToken \
  --chain 97 --etherscan-api-key $ETHERSCAN_API_KEY --rpc-url $RPC --guess-constructor-args --watch
```

Same for `contracts/locks/LiquidityLock.sol:LiquidityLock` and `contracts/locks/ReserveVault.sol:ReserveVault`. The Safe runs already-verified canonical code.

## Mainnet

1. Testnet deployment done, verified, and reviewed by the client.
2. Client approves every value in `config/bsc-mainnet.json` in writing, and confirms the five owners (separate people, hardware wallets).
3. Deployer funded with BNB for gas and with the USDT for pool and reserve.
4. `CONFIRM_MAINNET=I-UNDERSTAND-THIS-IS-MAINNET` and the step-by-step commands above with a mainnet RPC.
5. BscScan verification, `VerifyContracts`, then start the monitoring bot.

## Records

Manifests are written to `deployments/<chainId>/` only on `--broadcast`/`--resume`; transaction hashes are in `broadcast/<Script>/<chainId>/run-latest.json`. Commit both. See [`deployments/README.md`](./deployments/README.md).

## Rehearsal without a wallet

`script/rehearse-local.sh` runs everything above, plus the monitoring bot, on a throwaway local chain with chain ID 97, with the official Safe bytecode and a Uniswap-V2 AMM (the code PancakeSwap V2 forked) at the official PancakeSwap testnet addresses. Output goes to the git-ignored `deployments/.rehearsal/`. `KEEP_NODE=1` leaves the chain running so the dashboard can be viewed against it. It runs in CI on every pull request.
