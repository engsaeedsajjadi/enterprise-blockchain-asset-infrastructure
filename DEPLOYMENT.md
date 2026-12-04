# Deployment and release procedure

## Current release status

No contract has been deployed to testnet or mainnet from this repository. No deployer address, contract address, transaction hash, verified explorer source or Safe configuration is claimed. There is no automatic deployment in Next.js, CI or preview.

## Prerequisites

- Approved token name, symbol, initial supply, cap, recipient, governance owners and threshold.
- A validated Safe per critical operational role; verify exact network/version, implementation bytecode, owner set, threshold and recovery policy.
- Foundry, pinned compiler and OpenZeppelin release; clean lockfile and reproducible build.
- A funded **testnet-only** deployer in a hardware/offline or approved secret manager; RPC URL and private key supplied only to the deployment process, never committed or logged.
- Separate testnet/mainnet RPC, chain ID and explorer verification API configuration.

## Testnet sequence

1. Review source, constructor arguments, pinned dependency/compiler/optimizer settings and test results.
2. Set `BSC_TESTNET_RPC_URL`; verify `cast chain-id` returns 97. Do not point a testnet job at a mainnet RPC.
3. Run `forge fmt --check`, `forge build`, `forge test -vvv` and static analysis. Save tool versions and output.
4. Simulate and inspect constructor arguments. Deploy only with an explicit testnet operator action; this guide does not authorize or perform a deployment.
5. Record chain ID, commit, deployer, token address, constructor arguments (without secrets), transaction hash and block in `deployments/bsc-testnet.json` after a real transaction.
6. Verify exact source/compiler/optimizer/constructor arguments on BscScan Testnet. Re-read name, symbol, decimals, cap, total supply, roles, pause status and balances from an independent RPC.
7. Execute real testnet transfers, approval/transferFrom, authorized/unauthorized mint, cap boundary, burn, pause/unpause and Safe threshold workflow with test funds. Record tx hashes/receipts and outcomes.
8. Do not label the testnet release operational until explorer verification and all role/treasury checks pass.

## Mainnet safety gate

Mainnet deployment is deliberately manual and requires a separate explicit owner approval. Before it: close every Phase 0 open decision; complete independent audit/remediation; review signed release artifact and bytecode; validate Safe owners/threshold and signer ceremony; get written chain/address/economics approval; prepare monitoring/incident response; rehearse deployment and verification; and obtain a second-person change approval. Mainnet configuration and a UI flag alone are not authorization.

Never copy a testnet deploy key or manifest to mainnet. No CI or `build_and_start` step may deploy contracts. Do not transfer real assets until independent address/bytecode/Safe verification is complete.

## Verification and rollback

A non-upgradeable deployment cannot be rolled back in-place. If faulty, stop privileged operations, pause if safe and authorized, publish an incident notice, assess holders and migration options, and deploy a separately reviewed replacement only after governance approval. Preserve original contract and all evidence. Never imply that a replacement reclaims old balances.
