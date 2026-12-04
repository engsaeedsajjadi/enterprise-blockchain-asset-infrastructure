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

### Commands (BSC Testnet)

```bash
export RPC=$BSC_TESTNET_RPC_URL           # cast chain-id --rpc-url $RPC must print 97
export SIGNER="--ledger"                   # or: --account <keystore-name>

# 1. Safes — repeat with SAFE_LABEL=admin, minter, pauser (owner lists may differ per role)
SAFE_LABEL=treasury SAFE_OWNERS=0xOwner1,0xOwner2,0xOwner3 SAFE_THRESHOLD=2 \
  forge script script/DeployTreasury.s.sol --rpc-url $RPC $SIGNER            # simulate
SAFE_LABEL=treasury SAFE_OWNERS=0xOwner1,0xOwner2,0xOwner3 SAFE_THRESHOLD=2 \
  forge script script/DeployTreasury.s.sol --rpc-url $RPC $SIGNER --broadcast

# 2. Token (base units; 18 decimals)
TOKEN_NAME="..." TOKEN_SYMBOL="..." TOKEN_INITIAL_SUPPLY=... TOKEN_MAX_SUPPLY=... \
TOKEN_INITIAL_RECIPIENT=<treasury Safe> TOKEN_ADMIN_SAFE=<admin Safe> \
TOKEN_MINTER_SAFE=<minter Safe> TOKEN_PAUSER_SAFE=<pauser Safe> \
  forge script script/DeployToken.s.sol --rpc-url $RPC $SIGNER --broadcast

# 3. Source verification on BscScan Testnet (constructor args must match token.json)
forge verify-contract <token address> contracts/token/DigitalAssetToken.sol:DigitalAssetToken \
  --chain 97 --etherscan-api-key $ETHERSCAN_API_KEY --watch \
  --constructor-args $(cast abi-encode "constructor(string,string,uint256,uint256,address,address,address,address)" \
    "<name>" "<symbol>" <initial> <max> <recipient> <admin> <minter> <pauser>)

# 4. On-chain configuration check (read-only, no --broadcast)
TOKEN_ADDRESS=... TOKEN_ADMIN_SAFE=... TOKEN_MINTER_SAFE=... TOKEN_PAUSER_SAFE=... \
TREASURY_SAFE=... EXPECTED_TOKEN_NAME="..." EXPECTED_TOKEN_SYMBOL="..." EXPECTED_MAX_SUPPLY=... \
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
