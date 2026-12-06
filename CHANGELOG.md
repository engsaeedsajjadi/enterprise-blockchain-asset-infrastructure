# Changelog

## Unreleased — client requirements (DOLR)

### Changed
- **Token model replaced.** `DigitalAssetToken` (capped, mintable, pausable, role-based) is removed: its mint, pause and admin roles conflict with the client's fixed-supply requirement. `FixedSupplyToken` creates the whole supply once, enforces a 10,000,000,000 hard limit in the contract, and has no mint, burn, fee, pause or owner.
- Treasury Safe defaults to 3-of-5. A single treasury Safe replaces the separate admin/minter/pauser Safes, which have nothing left to do.
- `DeployToken.s.sol` replaced by `DeploySystem.s.sol`. Scripts accept chain 56 only with `CONFIRM_MAINNET`.
- Dashboard: reserve report, liquidity lock page, Trust Wallet link, send/receive/add-token; mint, burn, pause and role screens removed.

### Added
- `ReserveVault` (locked USDT reserve with on-chain report and backing per token) and `LiquidityLock` (12-month LP lock), both ownerless, on a shared `TimeLockedVault`.
- PancakeSwap V2 pool creation with LP minted straight into the lock; refuses pools that already have liquidity.
- `config/bsc-mainnet.json` with real USDT; `contracts/libraries/BscAddresses.sol`.
- Monitoring bot with Telegram alerts (`monitor/`), its tests, and an end-to-end bot check in the rehearsal.
- `CLIENT_REQUIREMENTS.md`: requirement-by-requirement traceability.
- Tests: 71 Solidity tests (including invariants and integration on official Safe and V2-AMM bytecode) and 20 bot tests.

## Unreleased — initial engineering baseline

### Added — treasury and deployment
- `script/DeployTreasury.s.sol`: creates Safe v1.4.1 (SafeL2) accounts through the official canonical factory on BSC Testnet. Refuses to run unless the factory, singleton and fallback handler match pinned official code hashes; enforces threshold ≥ 2, key-holder owners, no duplicates; re-checks the created Safe.
- `script/VerifyContracts.s.sol`: read-only post-deployment checks for token metadata, supply accounting, admin/role separation, pending admin transfers and each Safe's singleton, version, threshold, fallback handler, modules and guard.
- `contracts/interfaces/ISafe.sol`, `contracts/libraries/SafeV141.sol` (pinned canonical addresses and code hashes), `script/utils/SafeChecks.sol`, `script/utils/Cheats.sol`.
- `deployments/` manifests, written only on `--broadcast`/`--resume`.
- 29 integration tests on the official Safe bytecode (`test/integration/SafeTreasury.t.sol`, fixtures in `test/fixtures/safe-v1.4.1/`).

### Added — default deployment settings
- `config/bsc-testnet.json` with placeholder defaults: `Digital Asset Token` / `DAT`, 100 million initial supply to the treasury Safe, 1 billion cap, 2-of-N Safes. Safe owners are left empty and must be provided before a testnet deployment.
- Scripts read settings from the config and Safe/token addresses from earlier manifests; environment variables override for a single run. `DEPLOYMENTS_DIR` redirects manifests.
- `script/rehearse-local.sh`: full deployment rehearsal on a local chain ID 97 with official Safe bytecode; runs in CI. Output goes to the git-ignored `deployments/.rehearsal/`.
- `script/deploy-testnet.sh`: one-command BSC Testnet deployment for the operator's own computer. Creates encrypted keystores locally, fills empty Safe owners in the config, waits for faucet funding, deploys idempotently, runs `VerifyContracts`, and optionally verifies on BscScan. Tested against a local chain ID 97; not yet run on BSC Testnet.
- `test/DeployConfig.t.sol`: pins the defaults and the missing-owner, wrong-chain and missing-manifest errors.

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
