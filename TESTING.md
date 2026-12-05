# Testing and validation plan

## Smart contract tests

Foundry tests are under `test/`. Required coverage:

- Constructor name/symbol/18 decimals/initial supply/cap; zero address, zero cap and initial supply above cap reverts.
- ERC-20 transfer, `approve`, allowance decrement in `transferFrom`, zero/invalid recipients and insufficient balance/allowance.
- Authorized mint, unauthorized mint, zero recipient, exact cap boundary and over-cap revert.
- Holder burn, allowance-based `burnFrom`, unauthorized/insufficient allowance and cumulative `totalBurned` accounting.
- Pause/unpause role authorization; transfer, mint and burn blocked while paused.
- Default admin grants/revokes roles and delayed/two-step admin transition behavior.
- Fuzz amounts/addresses for supply and role invariants; invariant `totalSupply <= maxSupply`, burn accounting and unauthorized issuance.
- Integration tests (`test/integration/SafeTreasury.t.sol`) run against the official Safe v1.4.1 bytecode (fixtures in `test/fixtures/safe-v1.4.1/`, each hash-checked against the official deployment code hash) placed at its canonical addresses. No multisig behaviour is mocked. They cover:
  - `DeployTreasury`: configured owners/threshold, pinned proxy runtime; rejection of threshold 1, threshold above owner count, duplicate/contract owners, invalid labels, non-testnet chain and tampered factory code.
  - `DeployToken`: roles held only by Safes; rejection of a key account or a 1-of-N Safe as a role holder.
  - Multisig workflows: 2-of-3 mint by the minter Safe, cap enforcement through the Safe, treasury token and native transfers, single-signature (`GS020`) and non-owner (`GS026`) rejection, signature replay rejection, pause/unpause through the pauser Safe.
  - `VerifyContracts`: passes on the expected deployment; fails on wrong metadata, an extra role granted by a Safe, a pending admin transfer, an enabled module, an installed guard and a lowered threshold.

## Application tests

- API validation for unsupported networks and malformed addresses.
- No-RPC/unconfigured states, wrong-chain RPC, timeout/revert and log-query failure do not present fabricated zero values.
- Address, decimal and quantity parsing; wallet connection/rejection/account change/network change; wrong-chain switch; mainnet lock; receipt success/revert/timeout.
- Browser writes remain wallet-originated and no key/seed endpoints or environment variables are exposed in the client bundle.
- Responsive layout, dark/light theme, keyboard navigation and screen reader labels.

## Static analysis and release checks

Recommended: `forge fmt --check`, `forge build`, `forge test -vvv`, `slither .`, Solidity linter, dependency audit and manual review. Record compiler/tool/library versions and output. Treat warnings and analyzer findings as unresolved until triaged. A unit test pass is not a security audit.

## Network tests

Deploy only on BSC testnet with explicit approval. Verify explorer source, chain ID and bytecode; perform actual wallet transactions and Safe proposals using test assets; wait for receipts and re-read state using an independent RPC. Keep transaction hashes and logs in a testnet manifest. A mock, local simulation or compile is not proof of network deployment. No testnet deployment has yet been recorded in this repository.

## Current execution evidence

### Treasury and deployment scripts (branch `feat/treasury-deploy-verify`)

- Foundry `forge 1.5.1`, `solc 0.8.24`: **44 passed, 0 failed** (13 unit, 2 invariant with 128,000 calls each, 29 Safe integration).
- Slither 0.11.6, 102 detectors, `--fail-low`: **0 findings** (three intentional patterns are suppressed in place with a written reason).
- Local end-to-end rehearsal on an anvil chain with chain ID 97 and the official Safe bytecode at canonical addresses: four Safes and the token deployed with `--broadcast`, manifests written, `VerifyContracts` passed, a key account as admin was rejected, and a simulation wrote no manifest. This is a rehearsal of the scripts, **not** evidence of a BSC Testnet deployment.

### Initial baseline

- Solidity compilation: successful with `solc 0.8.24`, OpenZeppelin Contracts `5.6.1`, including token, testnet script, unit tests and invariant tests.
- Foundry: `forge 1.7.1`, run via the official transient Linux binary package; `forge test -vvv` completed with **14 passed, 0 failed** (12 unit tests and 2 stateful invariants).
- Stateless cap fuzz test: 256 runs. Each invariant: 256 runs × 500 calls (128,000 handler calls), with zero reverts in the generated handler sequence.
- No Slither/static-analysis run, independent audit, testnet deployment, explorer verification or real-chain transaction has been performed. These remain release gates, not implied by local tests.
- Next.js type generation, TypeScript, production build and platform healthcheck are validated separately during delivery; see the delivery report for current results.
