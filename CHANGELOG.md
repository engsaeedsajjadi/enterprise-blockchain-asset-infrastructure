# Changelog

## Unreleased — initial engineering baseline

### Added — treasury and deployment
- `script/DeployTreasury.s.sol`: creates Safe v1.4.1 (SafeL2) accounts through the official canonical factory on BSC Testnet. Refuses to run unless the factory, singleton and fallback handler match pinned official code hashes; enforces threshold ≥ 2, key-holder owners, no duplicates; re-checks the created Safe.
- `script/VerifyContracts.s.sol`: read-only post-deployment checks for token metadata, supply accounting, admin/role separation, pending admin transfers and each Safe's singleton, version, threshold, fallback handler, modules and guard.
- `contracts/interfaces/ISafe.sol`, `contracts/libraries/SafeV141.sol` (pinned canonical addresses and code hashes), `script/utils/SafeChecks.sol`, `script/utils/Cheats.sol`.
- `deployments/` manifests, written only on `--broadcast`/`--resume`.
- 29 integration tests on the official Safe bytecode (`test/integration/SafeTreasury.t.sol`, fixtures in `test/fixtures/safe-v1.4.1/`).

### Changed — deployment
- `DeployToken` no longer reads `DEPLOYER_PRIVATE_KEY`; the signer comes from the command line (`--ledger`, `--trezor`, `--account`). It now requires the admin, minter and pauser to be verified multisig Safes and writes `deployments/97/token.json` on broadcast. Constructor arguments are unchanged.

### Fixed
- Dashboard read `DEFAULT_ADMIN_ROLE` as `keccak256("DEFAULT_ADMIN_ROLE")`; OpenZeppelin defines it as `bytes32(0)`, so the real administrator was never shown as admin. Now uses `zeroHash`.
- Two `react-hooks/set-state-in-effect` lint errors in the dashboard; theme preference is now saved on toggle and storage access is wrapped in try/catch.

### Added
- GitHub Actions CI: `forge fmt --check`, build, unit/fuzz/invariant tests, gas report, Slither (fails on low severity and above), plus dashboard typecheck, lint and production build.
- Test pinning on-chain role identifiers to the values off-chain readers hard-code.
- `package-lock.json` for reproducible installs.

### Changed
- Applied `forge fmt` to contracts, tests and scripts (whitespace only).

- Completed Phase 0 requirements and Phase 1 architecture decisions.
- Added initial security, token, treasury, access-control, network, deployment, testing, API and operations specifications.
- Began an un-deployed BSC Testnet-first implementation. No independent audit, testnet deployment, explorer verification or mainnet authorization is claimed.
