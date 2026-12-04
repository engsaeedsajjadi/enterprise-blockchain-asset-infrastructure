# Changelog

## Unreleased — initial engineering baseline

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
