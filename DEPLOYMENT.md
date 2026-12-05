# Deployment and release procedure

## Current release status

No contract has been deployed to testnet or mainnet from this repository. No deployer address, contract address, transaction hash, verified explorer source or Safe configuration is claimed. There is no automatic deployment in Next.js, CI or preview.

## Prerequisites

- Approved token name, symbol, initial supply, cap, recipient, governance owners and threshold.
- A validated Safe per critical operational role; verify exact network/version, implementation bytecode, owner set, threshold and recovery policy.
- Foundry, pinned compiler and OpenZeppelin release; clean lockfile and reproducible build.
- A funded **testnet-only** deployer held in a hardware wallet (`--ledger`/`--trezor`) or a Foundry encrypted keystore (`cast wallet import`, then `--account`). The scripts never read a private key from the environment; never pass `--private-key` with a real key.
- Separate testnet/mainnet RPC, chain ID and explorer verification API configuration.

## Deployment scripts

| Script | Purpose | Chain | Writes |
| --- | --- | --- | --- |
| `script/DeployTreasury.s.sol` | Creates one Safe v1.4.1 (SafeL2) through the official canonical factory. Run once each for `treasury`, `admin`, `minter`, `pauser`. | 97 only | Safe proxy; `deployments/97/safe-<label>.json` on broadcast |
| `script/DeployToken.s.sol` | Deploys `DigitalAssetToken` after checking that the admin, minter and pauser are valid Safes with threshold ≥ 2. | 97 only | Token; `deployments/97/token.json` on broadcast |
| `script/VerifyContracts.s.sol` | Read-only verification of token metadata, supply accounting, role separation and every Safe's configuration. | 97 or 56 | Nothing |

Before sending anything, `DeployTreasury` and `DeployToken` confirm that the canonical factory, SafeL2 singleton and fallback handler on the connected chain match the code hashes pinned in `contracts/libraries/SafeV141.sol` (taken from the official `safe-deployments` package and re-derived from `safe-contracts` v1.4.1 artifacts). A mismatch stops the script with `CodeHashMismatch`.

Safe policy enforced by the scripts: threshold of at least 2; threshold not above the owner count; no duplicate, zero or contract owners (EIP-7702-delegated keys are allowed); canonical fallback handler; no modules; no guard. Changing that policy requires a reviewed code change, not an environment flag.

### Settings: `config/bsc-testnet.json`

The scripts read their settings from this file, so most runs need no variables. It currently holds **placeholder defaults**, to be replaced when the project owner decides:

| Setting | Default | Meaning |
| --- | --- | --- |
| `token.name` / `token.symbol` | `Digital Asset Token` / `DAT` | Fixed at deployment |
| `token.initialSupplyTokens` | `100000000` (100 million) | Minted to the treasury Safe at deployment; whole tokens |
| `token.maxSupplyTokens` | `1000000000` (1 billion) | Immutable cap; whole tokens |
| `safes.threshold` | `2` | Confirmations each Safe needs (minimum 2) |
| `safes.owners` | empty | Owner addresses, the same list for all four Safes. **Must be filled in** before a testnet deployment; the scripts stop with `NoSafeOwnersConfigured` until then |

To change a value later, edit the file and run the scripts again. Name, symbol and cap are fixed inside a deployed token, so changing them means deploying a new token; on testnet that is expected. An environment variable with the same purpose (`SAFE_OWNERS`, `SAFE_THRESHOLD`, `TOKEN_NAME`, `TOKEN_SYMBOL`, `TOKEN_INITIAL_SUPPLY`, `TOKEN_MAX_SUPPLY` in base units) overrides the file for one run, for example to give the minter Safe different owners.

`DeployToken` and `VerifyContracts` find the Safe and token addresses in the manifests from earlier steps (`deployments/97/`), so they do not need to be copied by hand.

### Rehearsal without a wallet

`script/rehearse-local.sh` runs the whole sequence below on a throwaway local chain with chain ID 97 and the official Safe bytecode, using the config defaults and anvil's public development accounts. It needs no RPC, wallet or test BNB, writes only to the git-ignored `deployments/.rehearsal/`, and runs in CI on every pull request. It proves the scripts work; it is not a testnet deployment.

### One command on your own computer (testnet trial)

```bash
npm ci
script/deploy-testnet.sh            # optional: ETHERSCAN_API_KEY=... for BscScan verification
```

It asks once for a keystore password, then:

1. Creates (once) four encrypted Foundry keystores in `~/.foundry/keystores`: `dat-testnet-deployer` and `dat-testnet-owner-1` to `-3`. Keys stay on that computer.
2. If `safes.owners` in the config is empty, writes the three owner addresses there.
3. Prints the deployer address and waits until it holds at least 0.02 tBNB. Fund it from the [BNB Chain testnet faucet](https://www.bnbchain.org/en/testnet-faucet); the faucet needs a human (captcha).
4. Deploys the four Safes and the token, skipping anything already recorded in `deployments/97/`, so it is safe to run again after an interruption.
5. Runs `VerifyContracts`, and verifies the token source on BscScan when `ETHERSCAN_API_KEY` is set.

It refuses to run unless the RPC reports chain ID 97. All three owner keys on one computer is acceptable **only** for a testnet trial; mainnet Safe owners must be separate people using hardware wallets. The script was tested end to end against a local chain with chain ID 97 and the official Safe bytecode, including waiting for funds, a repeat run that skipped finished steps, and constructor arguments matching the deployment transaction; it has not yet been run against BSC Testnet itself.

### Commands (BSC Testnet), step by step

```bash
export RPC=$BSC_TESTNET_RPC_URL           # cast chain-id --rpc-url $RPC must print 97
export SIGNER="--ledger"                   # or: --account <keystore-name>

# 1. Safes (owners and threshold from config/bsc-testnet.json)
for label in treasury admin minter pauser; do
  SAFE_LABEL=$label forge script script/DeployTreasury.s.sol --rpc-url $RPC $SIGNER --broadcast
done
# Leave out --broadcast first to simulate.

# 2. Token (parameters from the config; Safes from deployments/97/)
forge script script/DeployToken.s.sol --rpc-url $RPC $SIGNER --broadcast

# 3. Source verification on BscScan Testnet (constructor args must match deployments/97/token.json)
forge verify-contract <token address> contracts/token/DigitalAssetToken.sol:DigitalAssetToken \
  --chain 97 --etherscan-api-key $ETHERSCAN_API_KEY --watch \
  --constructor-args $(cast abi-encode "constructor(string,string,uint256,uint256,address,address,address,address)" \
    "<name>" "<symbol>" <initial> <max> <recipient> <admin> <minter> <pauser>)

# 4. On-chain configuration check (read-only)
DEPLOYER_ADDRESS=<deployer> forge script script/VerifyContracts.s.sol --rpc-url $RPC
```

Safe proxies need no source verification of their own: they run the already-verified canonical Safe code. Check them with step 4 and in the Safe interface. `VerifyContracts` cannot enumerate every role holder (roles are not enumerable on-chain); confirm the full `RoleGranted`/`RoleRevoked` history on BscScan as part of release evidence.

Simulations write nothing. Manifests are written only during `--broadcast`/`--resume`; transaction hashes are in `broadcast/<Script>/97/run-latest.json`. Commit both after a real testnet deployment.

## Testnet sequence

1. Review source, constructor arguments, pinned dependency/compiler/optimizer settings and test results.
2. Set `BSC_TESTNET_RPC_URL`; verify `cast chain-id` returns 97. Do not point a testnet job at a mainnet RPC.
3. Run `forge fmt --check`, `forge build`, `forge test -vvv` and static analysis. Save tool versions and output.
4. Simulate and inspect constructor arguments. Deploy only with an explicit testnet operator action; this guide does not authorize or perform a deployment.
5. Commit the manifests the scripts write to `deployments/97/` and the matching `broadcast/*/97/run-latest.json` files, together with the commit hash used.
6. Verify exact source/compiler/optimizer/constructor arguments on BscScan Testnet. Re-read name, symbol, decimals, cap, total supply, roles, pause status and balances from an independent RPC.
7. Execute real testnet transfers, approval/transferFrom, authorized/unauthorized mint, cap boundary, burn, pause/unpause and Safe threshold workflow with test funds. Record tx hashes/receipts and outcomes.
8. Do not label the testnet release operational until explorer verification and all role/treasury checks pass.

## Mainnet safety gate

Mainnet deployment is deliberately manual and requires a separate explicit owner approval. Before it: close every Phase 0 open decision; complete independent audit/remediation; review signed release artifact and bytecode; validate Safe owners/threshold and signer ceremony; get written chain/address/economics approval; prepare monitoring/incident response; rehearse deployment and verification; and obtain a second-person change approval. Mainnet configuration and a UI flag alone are not authorization.

Never copy a testnet deploy key or manifest to mainnet. No CI or `build_and_start` step may deploy contracts. Do not transfer real assets until independent address/bytecode/Safe verification is complete.

## Verification and rollback

A non-upgradeable deployment cannot be rolled back in-place. If faulty, stop privileged operations, pause if safe and authorized, publish an incident notice, assess holders and migration options, and deploy a separately reviewed replacement only after governance approval. Preserve original contract and all evidence. Never imply that a replacement reclaims old balances.
