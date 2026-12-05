# Atlas — Digital Asset Infrastructure

A Next.js operations console and Solidity release candidate for a capped ERC-20 on BNB Smart Chain. The chain is the authority for token balances, supply, roles and treasury custody. The dashboard reads from configured RPC endpoints; wallet writes are signed by the connected wallet. Treasury transfers are executed by a Safe smart account, not by a custom multisig contract.

> **Safety status:** This repository does not contain a deployed token or treasury, and has not been independently audited. No mainnet deployment or real-asset action has been performed. Do not use for production custody or issuance before owner decisions, testnet validation, independent security review and explicit release approval.

## Current state

- Phase 0 requirements and Phase 1 architecture are in [`REQUIREMENTS.md`](./REQUIREMENTS.md) and [`ARCHITECTURE.md`](./ARCHITECTURE.md).
- The web console supports BSC testnet/mainnet configuration, on-chain reads, an injected wallet, transaction status, and an honest unconfigured state.
- `contracts/token/DigitalAssetToken.sol` is a non-upgradeable OpenZeppelin ERC-20 candidate with an immutable cap, RBAC, delayed default admin, pause and holder/allowance burn.
- Safe is the treasury address. This repository intentionally does not implement custom multisig or a second withdrawal controller.
- Deployment/testnet work is not represented as complete until real transactions and explorer verification are recorded in a release manifest.

## Run the web application

```bash
npm install
cp .env.example .env.local
# Set DATABASE_URL for the template health check. Set BSC_TESTNET_RPC_URL and
# contract/Safe addresses only when you have real, verified testnet deployments.
npm run dev
```

The dashboard defaults to BSC Testnet. Without configured chain settings, metrics are deliberately shown as unavailable rather than populated with sample values. Injected EIP-1193 wallets (including wallet-browser and externally provided WalletConnect-compatible providers) work without additional credentials. Native WalletConnect QR pairing is intentionally not bundled until its provider dependency passes a separate security review. See [`API_DOCUMENTATION.md`](./API_DOCUMENTATION.md) and [`NETWORKS.md`](./NETWORKS.md) for server-side configuration.

## Contract development

The repository includes a Foundry configuration and tests. OpenZeppelin is installed from npm (see `remappings.txt`). Install Foundry, then run:

```bash
npm ci
forge build
forge test -vvv
```

Deployment uses `script/DeployTreasury.s.sol` (Safe accounts), `script/DeployToken.s.sol` and the read-only `script/VerifyContracts.s.sol`, with settings in `config/bsc-testnet.json` (placeholder defaults until the owner decides). To see the whole flow without a wallet, run `script/rehearse-local.sh`; to deploy to BSC Testnet from your own computer in one command, run `script/deploy-testnet.sh`. See [`DEPLOYMENT.md`](./DEPLOYMENT.md).

Pin the OpenZeppelin release to the version declared in `package.json` and lockfile before a release; preserve the generated dependency lock and compiler settings. Do not deploy until [`SECURITY.md`](./SECURITY.md), [`DEPLOYMENT.md`](./DEPLOYMENT.md), and [`TESTING.md`](./TESTING.md) gates are satisfied.

## Documentation map

- [Requirements](./REQUIREMENTS.md) · [Architecture](./ARCHITECTURE.md)
- [Security](./SECURITY.md) · [Token](./TOKEN_SPECIFICATION.md) · [Treasury](./TREASURY_SPECIFICATION.md)
- [Access control](./ACCESS_CONTROL.md) · [Networks](./NETWORKS.md) · [Deployment](./DEPLOYMENT.md)
- [Testing](./TESTING.md) · [API](./API_DOCUMENTATION.md) · [Operations](./OPERATIONS_GUIDE.md)
- [Troubleshooting](./TROUBLESHOOTING.md) · [Changelog](./CHANGELOG.md)

## Mainnet policy

Mainnet writes are denied by default. `ALLOW_MAINNET_WRITES=true` is an explicit application operator gate, not a project-owner authorization and not a deployment command. Production deployment requires a separate approved change, verified Safe signers/threshold, release evidence and written owner approval. No private key belongs in this repository or any browser variable.
