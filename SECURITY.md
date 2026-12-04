# Security policy and internal review status

## Status and scope

This file is an internal security design record, not an independent audit. No independent auditor has reviewed or certified this release candidate. No contract has been deployed in the current delivery. Passing a compile or ordinary unit test is not proof of security.

## Security controls

- OpenZeppelin Contracts 5.x implementations are imported, not copied.
- Token is non-upgradeable, capped and has no arbitrary external calls.
- `MINTER_ROLE` and `PAUSER_ROLE` are separate from the delayed, single-holder default-admin mechanism; production authorities are intended to be distinct Safe accounts with reviewed threshold governance.
- Token holders can burn their own tokens; `burnFrom` consumes allowance. No privileged seizure/burn role is implemented.
- Treasury assets are held by a Safe account whose threshold is enforced on-chain. The web application cannot withdraw from it or sign on its behalf.
- Backend routes are read-only, validate network/address input, verify the RPC chain ID, avoid caching and never return RPC URLs.
- Browser transactions are signed by an injected EIP-1193 wallet; private keys and seed phrases are never requested or transmitted. A native WalletConnect QR SDK is not bundled until its dependency tree passes a separate security review.
- Mainnet writes are locked unless an operator explicitly enables them; this does not authorize deployment.

## Threats to resolve before release

| Finding / risk | Severity | Location | Abuse scenario | Mitigation and required verification |
|---|---|---|---|---|
| Default administrator compromise | Critical | `DEFAULT_ADMIN_ROLE` | Attacker grants itself mint/pause roles or removes the intended operators | Assign the role to a verified Safe; verify the on-chain Safe, threshold, owners and delayed admin-transfer configuration; test role grant/revoke and delayed transfer |
| Minter Safe compromise / excessive issuance | High | `mint` | Threshold compromise issues supply up to the cap | Separate issuance Safe, owner-approved issuance policy, immutable cap, monitoring of `TokensMinted` and cap invariant; fuzz cap boundary |
| Pause-key abuse or unavailable incident response | High | `PAUSER_ROLE` | Attacker freezes token operations or no authorized signer can respond | Dedicated Safe, documented incident and unpause process, signer availability exercise; test authorized/unauthorized pause |
| Wrong/malicious RPC or contract address | High | Runtime environment and dashboard | False state is displayed or wallet signs against a counterfeit token | Chain-ID check, independently verify addresses/source on BscScan and a second RPC; environment review and release manifest |
| Safe deployment/version mismatch | High | Treasury | Funds sent to an address not governed by the expected Safe implementation | Confirm network support, Safe singleton/factory version, bytecode and owners/threshold via official Safe tooling before funding; no assumption from UI availability |
| Incomplete event window | Medium | `/api/v1/dashboard` | An operator mistakes recent logs for full transaction history | UI labels bounded block lookback; production analytics requires a reorg-aware indexer and independent reconciliation |
| Web wallet / user error | Medium | Browser | Wrong network, recipient or amount is signed | Display target chain, recipient and amount; wallet confirmation; receipt-based status; test wrong-chain and rejected-signature paths |
| Supply definition ambiguity | Medium | Token/UI | Treasury holdings are misreported as circulating supply | Do not label circulating supply until owner approves a formula and required addresses/indexing |

## Validation required

Before any production release: pinned dependency/compiler review; Foundry unit, fuzz and invariant suites; Slither and Solidity lint; reproducible build; manual review of constructor/role paths, Safe custody, RPC and transaction UI; independent third-party audit; remediation/retest evidence; testnet deployment and real transaction verification; mainnet change approval and key ceremony. Record tool versions, commit, findings, severity, proof of fix and test result. Do not describe internal checks as an audit.

## Reporting

Do not place exploit details or secrets in public issues. Production maintainers should create a private security contact and response SLA before testnet funding. Revoke or rotate compromised Safe owners/roles through their on-chain governance procedures; never ask users for seed phrases.
