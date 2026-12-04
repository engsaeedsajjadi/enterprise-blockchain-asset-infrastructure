# Phase 1 — System architecture

**Status:** Implementation baseline. The code in this repository is an un-deployed release candidate, not an audit or production certification.

## 1. Context and trust boundaries

```text
┌──────────────────────────── Browser / operator ────────────────────────────┐
│ Next.js dashboard · injected EIP-1193 wallet · review/sign in wallet       │
│ No seed phrase, private key, custody service, privileged server signer      │
└───────────────┬───────────────────────────────┬───────────────────────────┘
                │ HTTPS /api/v1 (read-only)      │ wallet RPC (user approval)
                ▼                               ▼
┌──────────────────────────── Application layer ────────────────────────────┐
│ Next.js route handlers · input validation · no-cache chain reads           │
│ RPC URL from server environment · no server-side transaction signing       │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │ JSON-RPC eth_call / eth_getLogs
                                ▼
┌──────────────────── BNB Smart Chain (authoritative) ───────────────────────┐
│ DigitalAssetToken (ERC-20 + capped supply + RBAC + pause)                   │
│ Safe smart account directly holds treasury assets and enforces threshold   │
│ BSC testnet first; BSC mainnet only after independent approval             │
└────────────────────────────────────────────────────────────────────────────┘

Future, separately validated adapter: TRON / TVM / TRC-20 / TronLink.
```

The dashboard and PostgreSQL are not balance or permission authorities. PostgreSQL is retained only because it is part of the host template/health check; the current blockchain read path does not persist user addresses or invent an index. A future indexer may persist canonical block/event cursors with reorg handling, but must always be reconcilable to contract logs and a pinned chain.

## 2. Components and responsibilities

### Smart-contract layer
- **`DigitalAssetToken`:** OpenZeppelin ERC-20, ERC20Capped, ERC20Burnable, ERC20Pausable, `AccessControlDefaultAdminRules`; non-upgradeable. Constructor fixes metadata/cap and distributes initial supply. `mint` requires `MINTER_ROLE`; holders burn their own tokens and `burnFrom` requires allowance; no arbitrary forced burn.
- **Supply accounting:** cap is immutable; `totalSupply()` is the current outstanding supply; `totalBurned()` is a cumulative counter. Standard `Transfer(0x0, account, amount)` / `Transfer(account, 0x0, amount)` events and explicit mint/burn events support independent reconciliation.
- **Treasury:** no custom withdrawal contract in the MVP. A verified Safe smart account is the treasury address and holds the assets itself. It can hold native BNB and ERC-20 assets; its own threshold governs transfers. This avoids a second privileged path and avoids implementing a novel multisignature algorithm.
- **Emergency control:** only `PAUSER_ROLE` can pause/unpause. Pausing blocks token updates; it does not recover, confiscate or move assets.

### Application and Web3 layer
- `src/lib/blockchain.ts` is a server-only BNB read adapter. RPC credentials stay in server environment variables. It checks the RPC-reported chain ID, reads token metadata/supply/pause state, treasury/native balances, connected-wallet balance/roles, and a bounded recent transfer-log window.
- `/api/v1/networks` reveals public chain IDs/explorer metadata and whether required server settings exist, never the RPC URL.
- `/api/v1/dashboard` returns on-chain values or explicit `unconfigured`, `chain-mismatch`, `degraded` or `unavailable` states. Responses are not cacheable. The event sample is not a complete historical index.
- Browser wallet transactions go from an injected EIP-1193 provider to the selected chain. WalletConnect-compatible providers work when supplied by the host wallet/browser; native QR pairing is deferred pending dependency/security review. The server has no signing key. Contract access checks remain authoritative even if the UI incorrectly enables a button.
- Mainnet transaction UI is gated by `ALLOW_MAINNET_WRITES=true`; this is an operational guard, not a replacement for owner authorization, Safe thresholds or a deployment approval.

### Network boundary

| Network | Chain ID | First-release status | RPC and transaction policy |
|---|---:|---|---|
| BNB Smart Chain Testnet | 97 | Primary engineering target | `BSC_TESTNET_RPC_URL`; use test assets only |
| BNB Smart Chain Mainnet | 56 | Read/write configuration is opt-in; deployment not authorized | `BSC_MAINNET_RPC_URL`; writes locked unless explicitly enabled; never deploy automatically |
| TRON Shasta/Nile and Mainnet | Network-specific | Future phase, not implemented | Dedicated TVM/TRC-20 adapter, wallet, RPC, explorer, tests and verification required |

Chain IDs and BNB explorer metadata are public protocol configuration, not secrets. RPC URLs are injected at runtime and are never serialized into client responses. Values are documented against BNB Chain's official wallet/network documentation. Confirm them and the selected provider again before deployment.

## 3. Role and authority model

| Role / control | Permitted action | Intended controller | Constraint |
|---|---|---|---|
| `DEFAULT_ADMIN_ROLE` | Grant/revoke other roles; start delayed default-admin transfer | Dedicated Safe, verified at deployment | OpenZeppelin single-holder/two-step delayed admin rules; never an unprotected operator EOA |
| `MINTER_ROLE` | Mint to a nonzero recipient up to immutable cap | Separate issuance Safe | No schedule is implied; every mint is on-chain and evented |
| `PAUSER_ROLE` | Pause/unpause token updates | Separate incident-response Safe | Pause authority does not transfer or burn assets; Safe governance defines approvals |
| Holder / approved spender | Burn self / burnFrom within allowance | Token holder or authorized spender | No privileged seizure/forced burn |
| `AUDITOR_ROLE`, `OPERATOR_ROLE`, `TREASURY_MANAGER_ROLE` | Not defined | Not applicable | Avoid unused roles; read-only auditors need no on-chain authority |

A Safe contract must be verified as a deployed, supported Safe version on the selected chain, with owners/threshold reviewed out of band. Safe's deployment/version and service support can vary by network. Do not assume that an address is Safe because it looks like a contract or because the Safe UI can open it. Never invent owner counts or a threshold in the dashboard.

## 4. Key design decisions

1. **Non-upgradeable contracts.** No proxy, implementation admin or hidden upgrade route. A change to core logic requires a new deployment, migration plan and owner approval.
2. **OpenZeppelin primitives.** Use the installed stable 5.x package without copying or modifying upstream implementation.
3. **Fixed maximum supply.** The constructor rejects zero cap and initial supply above cap. Cap cannot be changed later. No mint bypass.
4. **Burn model.** Standard user/allowance burn only. A `BURNER_ROLE` is intentionally omitted because no third-party seizure requirement is approved.
5. **Direct Safe custody.** The Safe is the treasury. Do not deploy an intermediary whose owner could transfer around Safe approvals.
6. **No oracle-derived dollar value.** No trustworthy pricing source or valuation policy is approved.
7. **No server-side signer.** The server reads only; all writes require a user wallet signature. Treasury transfers use Safe's own multi-owner workflow.
8. **No synthetic historical metrics.** Direct RPC log range is a rolling sample. Complete transaction analytics requires a separate indexer with checkpoints, reorg rollback and backfill.
9. **TRON is a separate implementation.** EVM bytecode, BSC chain IDs, explorer URLs, wallet APIs, gas model and Safe assumptions are not copied to TRON.

## 5. Data and transaction flows

### Read path
1. The operator selects Testnet/Mainnet; the client requests `/api/v1/dashboard?network=...`.
2. Server resolves the environment-bound RPC for that key and queries `eth_chainId`.
3. If the chain does not match, the route returns a mismatch and no contract data is presented.
4. The route reads contracts and logs from the verified chain endpoint; unavailable/invalid values remain unavailable, not `0`.
5. The client renders raw-source status, block number and an explorer link. Wallet balance/role reads are scoped to the currently connected address.

### Token transaction path
1. Operator connects a supported injected wallet and confirms the account and chain.
2. Dashboard prepares the contract call; the wallet displays and signs it.
3. The chain enforces role, pause, allowance and cap rules. The application polls receipt status and refreshes state.
4. No private key or signature is posted to the application API. A submitted hash is not called successful until a successful receipt is observed.

### Treasury transaction path
1. Safe owners create a proposal in the official Safe interface (or a separately verified Safe transaction service integration).
2. Owners inspect target, calldata, asset, amount and nonce; collect the configured Safe threshold.
3. Safe executes on-chain; the dashboard reads resulting balances/events.

## 6. Threat model and controls

| Threat | Primary control | Remaining limitation |
|---|---|---|
| Unauthorized issuance / role escalation | `onlyRole`, delayed Safe admin, distinct operational Safe policies, contract tests | Compromised Safe threshold or governance error remains high impact |
| Cap bypass / accounting error | OpenZeppelin cap hook, immutable cap, invariants, Transfer reconciliation | Must test the exact pinned dependency/compiler build |
| Key compromise | No server-held keys; Safe owners should use hardware-backed independent signers | Wallet endpoints and owner devices remain attack surfaces |
| Wrong chain/RPC | Chain-ID verification; explicit network selector; no implicit fallback | Malicious/incorrect RPC can lie; use trusted providers and independent explorer checks |
| RPC outage/stale data | Explicit degraded state, block number, no false zero, multiple providers as production requirement | Current prototype has no provider failover/indexer |
| Malicious UI/API | Writes are signed in wallet and checked on-chain; Safe threshold for treasury | Independently verify contract address/source and calldata; UI is not a security boundary |
| Reentrancy/external-call attack | Token has no arbitrary external calls; treasury uses Safe's reviewed execution logic | Safe version/deployment must be verified; future integrations require review |
| Replay / bad signature | No custom signature scheme; EVM wallet and Safe handle chain-aware signing | Cross-chain/domain behavior must be checked for any later permit/bridge feature |
| Event omission / reorg | Sample bounded and marked; explorer link; future indexer needs confirmations/reorg rollback | Recent sample is not a canonical full ledger |

## 7. Deployment and release boundaries

- Contract addresses, constructor parameters, code hash, chain ID, deployer and transaction hash are recorded in an immutable release manifest only after a real testnet deployment.
- The deploy key is ephemeral/offline or protected in a hardware/CI secret manager. It is never written to repository, frontend environment, logs or artifacts.
- The testnet and mainnet deploy scripts use distinct RPC/keys and require explicit network selection. Mainnet script is not run by CI or preview build.
- Verify exact source/compiler/optimizer/constructor arguments on BscScan; compare bytecode and deployed getters; independently re-read using a second RPC/explorer.
- TRON delivery is a separate architecture/security/test/review gate; no “compatible” claim until Shasta/Nile test deployment and wallet/transaction tests pass.

## 8. Mermaid deployment view

```mermaid
flowchart LR
  Operator --> UI[Next.js Dashboard]
  UI -->|read-only, no-store| API[/api/v1/]
  API -->|env RPC URL| BSC[BNB Smart Chain]
  Wallet[Injected wallet] -->|user-approved transaction| BSC
  BSC --> Token[DigitalAssetToken]
  Safe[Safe smart account / treasury] -->|holds assets; threshold controls execution| BSC
  Safe --> Token
  BSC -->|events + state| API
```
