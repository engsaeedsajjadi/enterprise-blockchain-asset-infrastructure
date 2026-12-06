# Phase 0 — Requirements and scope

> **Superseded for the client deliverable.** The client's requirements in [`CLIENT_REQUIREMENTS.md`](./CLIENT_REQUIREMENTS.md) replace the token model below: the token now has a fixed supply with no mint, burn, pause or roles, and the system adds a locked USDT reserve, a PancakeSwap pool with a 12-month LP lock, a 3-of-5 treasury Safe and a monitoring bot. This file is kept as the original engineering baseline.

**Status:** Baseline approved for engineering; commercial/token-economics decisions remain open.  
**Release target:** BNB Smart Chain Testnet first. No production deployment has been performed or authorized.

## 1. Product objective

Provide a non-custodial digital-asset control plane around a capped ERC-20 on BNB Smart Chain. On-chain contracts are the authority for balances, supply and permissions. The web application is an operations and observation interface; it is not a custody layer, transaction authorizer, balance database, price oracle or substitute for a multisignature wallet.

## 2. Phase 1 MVP boundary

### Included
- A non-upgradeable ERC-20 implementation using a pinned OpenZeppelin Contracts 5.x dependency.
- Constructor-defined name, symbol, initial recipient, initial supply and immutable maximum supply; 18 decimals unless an approved requirement changes it.
- `MINTER_ROLE`, `PAUSER_ROLE`, delayed single-holder `DEFAULT_ADMIN_ROLE`, holder-authorized `burn` and allowance-authorized `burnFrom`; cap enforcement and on-chain mint/burn accounting events.
- Treasury assets held by a separately configured Safe smart account. The Safe's on-chain owners and threshold, not this dashboard, determine who can execute transfers.
- A Next.js operations dashboard with injected EIP-1193 wallet connection, BSC network detection/switch request, direct wallet-signed token operations, read-only server-side JSON-RPC, live contract metrics, and a bounded recent `Transfer` event view.
- Versioned read API (`/api/v1`) that returns chain-derived values or explicit unconfigured/unavailable states. RPC credentials stay server-side.
- Repeatable contract source, unit/invariant test source, environment templates, network/deployment instructions and security/operations documentation.

### Explicitly excluded until separately approved and verified
- Mainnet deployment, real-asset transfers, private-key handling, token economics, fiat valuation, redemption promises, yield, distribution schedules, transfer restrictions, forced freezes/recovery, custom multisig code, automatic Safe deployment, custom oracle, centralized signing, TRON contract, production event-indexing database and independently audited/production-ready claims.
- A fabricated holder count, circulating supply, transaction total, USD portfolio value, pending Safe request or synthetic history. These values are omitted or clearly labelled unavailable until a trustworthy source and definition exist.

## 3. Functional requirements

| ID | Requirement | Source of truth / acceptance |
|---|---|---|
| FR-01 | Standard ERC-20 transfer, approval, allowance and balance functions | OpenZeppelin ERC-20 implementation; contract tests |
| FR-02 | Initial and maximum supply | Constructor validation; immutable cap; fuzz/invariant assertion `totalSupply <= maxSupply` |
| FR-03 | Authorized mint and auditable burn | Role check for mint; ERC-20 holder/allowance rules for burn; events; unauthorized-call tests |
| FR-04 | Emergency pause | Dedicated pause role; transfers, mint and burns pause through OpenZeppelin pausing hook; pause/unpause access tests |
| FR-05 | Administrative safety | OpenZeppelin `AccessControlDefaultAdminRules` with a transfer delay; authority assigned to a verified multisig during deployment |
| FR-06 | Treasury custody | Token and native assets reside at the configured Safe address; balances read from BNB RPC; withdrawals are proposed/executed in Safe |
| FR-07 | Wallet safety | Request accounts only; never request, collect, store or transmit seed phrases/private keys |
| FR-08 | Network awareness | BSC mainnet (56) and testnet (97) identification; reject wrong-chain reads; request wallet chain switch; no silent test/mainnet substitution |
| FR-09 | Traceability | Standard ERC-20 `Transfer`/`Approval`, role, pause and custom supply events; dashboard labels event lookback and links to BscScan |
| FR-10 | Honest reporting | Missing configuration, stale/unavailable RPC and incomplete history are visibly distinguished from zero values |
| FR-11 | Mainnet safeguards | Mainnet writes remain locked unless an operator explicitly sets `ALLOW_MAINNET_WRITES=true`; deployment itself is a separate manual process and still requires owner approval |
| FR-12 | TRON readiness | Network-provider boundary is documented; no claim of TRC-20/TVM support until a separate implementation and testnet validation |

## 4. Non-functional requirements

- **Security:** least privilege, no secrets in source/client bundles, audited upstream libraries, explicit mainnet guard, no bespoke multisig, fail closed on chain-ID mismatch.
- **Correctness:** chain state is authoritative; fixed-point units are used for contract writes; all API quantities are serialized as decimal strings where needed.
- **Availability:** provider errors are surfaced as degraded/unavailable, never converted to zero; multiple RPC providers and durable indexing are a later operational requirement.
- **Maintainability:** Solidity/business policy is separated from chain-specific deployment and web presentation; no proxy in the MVP.
- **Privacy:** wallet addresses are held in client memory for the current session and sent only as a query input for balance/role reads; no authentication or server-side wallet profile is implied.
- **Responsive UX:** desktop, tablet and mobile layouts; light/dark theme; keyboard-accessible controls and visible transaction state.

## 5. Assumptions for initial engineering

1. Fungible token, ERC-20 compatible, 18 display decimals.
2. Maximum supply is fixed at deployment; no post-deployment cap increase.
3. Initial and future issuance are not specified commercially. Constructor arguments and mint authorization are technical mechanisms, not an issuance promise.
4. Any privileged production addresses supplied to a deployment must be separately verified Safe smart accounts. The deployer is not retained as a privileged EOA by default.
5. The Safe itself holds treasury assets. There is no secondary treasury controller that can bypass the Safe threshold.
6. Testnet is the only authorized deployment target until the project owner explicitly approves a mainnet release.

## 6. Open decisions — owner input required before release

- Legal token name/symbol and any trademark constraints.
- Economic purpose, backing, redemption rights, valuation and jurisdictional/compliance requirements.
- Initial supply, maximum supply, recipient and distribution/vesting schedule.
- Whether `totalSupply` or a separately defined metric is “circulating”; treatment of tokens held by treasury, vesting contracts or other restricted addresses.
- Whether holders may transfer freely and whether any transfer restrictions are required.
- Whether burning by holders is sufficient; no privileged third-party burn is included without an approved policy.
- Number of Safe owners, threshold, signer recovery and key-custody procedure.
- Which distinct Safe(s) hold default-admin, minter and pauser authority; whether any role must be renounced or delayed.
- Pause authority, incident response, unpause approval and emergency communication process.
- Treasury asset allowlist, withdrawal approvals, limits and accounting policy.
- BSC RPC vendors, rate limits, block confirmation/finality policy and production indexing/retention requirements.
- Whether the dashboard needs authenticated enterprise users, audit logs, SSO, notifications or a self-hosted Safe Transaction Service.
- TRON timeline, custody model, token parity and separate deployment/verification requirements.

## 7. Acceptance gates

A testnet release candidate is not production approval. The candidate must compile against the pinned dependency; pass unit, access-control, fuzz and invariant tests; pass static analysis; have reviewed deployment arguments and Safe addresses; deploy only with explicit testnet authorization; verify source on the correct explorer; and demonstrate real testnet reads/writes using a test wallet. Independent audit, owner decisions, production RPC/indexer configuration and a separate written mainnet authorization remain required before a mainnet release.
