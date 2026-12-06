# DOLR Digital Asset Infrastructure

A reserve-backed BEP-20 token system on BNB Smart Chain, built to the client's requirements (see [`CLIENT_REQUIREMENTS.md`](./CLIENT_REQUIREMENTS.md)).

| Part | What it is |
| --- | --- |
| `FixedSupplyToken` | BEP-20, 18 decimals, whole supply created once at deployment, hard limit 10,000,000,000. No mint, burn, transfer fee, pause, blacklist, owner or admin. Not upgradeable. |
| Treasury Safe | Official Safe v1.4.1 multisig, **3-of-5** by default. Holds the tokens not placed in the pool. |
| `ReserveVault` | Holds the USDT reserve (minimum 500), locked for 12 months by default. No owner. Reports reserve, minimum and exact backing per token on-chain. |
| PancakeSwap V2 pool | DOLR/USDT pair created by the deployment script. |
| `LiquidityLock` | Receives the pool's LP tokens directly from `addLiquidity` and locks them for 12 months. No owner. |
| Monitoring bot | `monitor/`: watches the chain and sends Telegram alerts. |
| Dashboard | Next.js app: supply, reserve report, locks, treasury, Trust Wallet/MetaMask send and receive. |

Nothing has been deployed to a public network yet, and no independent security audit has been performed.

## Quick start

```bash
npm ci
forge build && forge test          # 71 Solidity tests (unit, fuzz, invariant, integration)
npm run test:monitor               # 20 monitoring-bot tests
script/rehearse-local.sh           # full deployment + bot on a local chain, no wallet needed
```

Deploy to BSC Testnet from your own computer: `script/deploy-testnet.sh` (see [`DEPLOYMENT.md`](./DEPLOYMENT.md)). Settings live in `config/bsc-testnet.json` and `config/bsc-mainnet.json`.

Dashboard: `npm run dev` with `BSC_TESTNET_RPC_URL` set; contract addresses are read from `deployments/97/` automatically. Monitoring bot: `RPC_URL=… TELEGRAM_BOT_TOKEN=… TELEGRAM_CHAT_ID=… npm run monitor` (see [`OPERATIONS_GUIDE.md`](./OPERATIONS_GUIDE.md)).

## Documents

[`ARCHITECTURE.md`](./ARCHITECTURE.md) · [`TOKEN_SPECIFICATION.md`](./TOKEN_SPECIFICATION.md) · [`TREASURY_SPECIFICATION.md`](./TREASURY_SPECIFICATION.md) · [`ACCESS_CONTROL.md`](./ACCESS_CONTROL.md) · [`SECURITY.md`](./SECURITY.md) · [`DEPLOYMENT.md`](./DEPLOYMENT.md) · [`TESTING.md`](./TESTING.md) · [`NETWORKS.md`](./NETWORKS.md) · [`API_DOCUMENTATION.md`](./API_DOCUMENTATION.md) · [`OPERATIONS_GUIDE.md`](./OPERATIONS_GUIDE.md) · [`TROUBLESHOOTING.md`](./TROUBLESHOOTING.md) · [`CHANGELOG.md`](./CHANGELOG.md) · [`REQUIREMENTS.md`](./REQUIREMENTS.md)

## Repository layout

```
contracts/token/FixedSupplyToken.sol      contracts/locks/{TimeLockedVault,ReserveVault,LiquidityLock}.sol
contracts/interfaces/{ISafe,IPancakeV2}.sol   contracts/libraries/{SafeV141,BscAddresses}.sol
script/DeployTreasury.s.sol  script/DeploySystem.s.sol  script/VerifyContracts.s.sol
script/deploy-testnet.sh     script/rehearse-local.sh   script/utils/
test/unit  test/invariant  test/integration  test/fixtures (official Safe and Uniswap-V2 bytecode)
monitor/   src/ (dashboard)   config/   deployments/   .github/workflows/ci.yml
```
