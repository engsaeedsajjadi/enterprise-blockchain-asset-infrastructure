# Architecture

```
                         ┌──────────────────────────────┐
                         │  Treasury Safe (3-of-5)       │
                         │  Safe v1.4.1 SafeL2 proxy     │
                         └──────▲───────────▲────────────┘
            8,000,000,000 DOLR  │           │ after 12 months only
                                │           │
┌─────────────────────┐   ┌─────┴─────┐  ┌──┴──────────────┐  ┌─────────────────────┐
│ FixedSupplyToken    │   │ Liquidity │  │ ReserveVault    │  │ PancakeSwap V2      │
│ 10B fixed, no admin │──▶│ Lock      │  │ ≥500 USDT,      │  │ DOLR/USDT pair      │
│                     │   │ (LP)      │◀─┤ locked 12 mo.   │  │                     │
└─────────┬───────────┘   └─────▲─────┘  └─────────────────┘  └──────────▲──────────┘
          │ 2,000,000,000 DOLR   │ LP tokens minted straight into the lock │
          └──────────────────────┴─────────── addLiquidity ──────────────┘

Off-chain: monitoring bot (monitor/) → Telegram    Dashboard (src/) → wallets (MetaMask, Trust Wallet)
```

## Layers

**Contracts** (`contracts/`). `FixedSupplyToken` (ERC-20 from OpenZeppelin 5.6.1, nothing added but the constructor checks). `TimeLockedVault` is an abstract, ownerless time lock; `LiquidityLock` and `ReserveVault` extend it. `ReserveVault` adds the reserve report. No contract is upgradeable and none has an owner.

**Third-party contracts, used not rewritten.** Safe v1.4.1 for the treasury (pinned by code hash), PancakeSwap V2 for the pool (official addresses). The project implements no multisignature or AMM logic.

**Deployment** (`script/`). Foundry scripts, settings in `config/`, records in `deployments/<chainId>/`:
1. `DeployTreasury.s.sol` creates the treasury Safe.
2. `DeploySystem.s.sol` creates token, pair, liquidity lock and reserve vault in one run, adds liquidity into the lock, deposits the reserve, and checks the result.
3. `VerifyContracts.s.sol` re-checks everything read-only at any time.

`deploy-testnet.sh` runs all three from an operator's computer; `rehearse-local.sh` runs them on a local chain with the official Safe and V2-AMM bytecode (also in CI).

**Monitoring** (`monitor/`). TypeScript service with viem. Polls confirmed blocks in ranges with a persisted checkpoint, applies pure rule functions (`rules.ts`) to events and to a state snapshot, and sends alerts to Telegram once each, retrying failures without skipping blocks.

**Dashboard** (`src/`). Next.js. Server routes read the chain through a server-side RPC; addresses come from environment variables or the deployment manifests. Wallet actions (send, approve, add token) are signed in the user's wallet; the app never sees keys.

## Decisions

| Decision | Reason |
| --- | --- |
| No mint, burn, fee, pause or owner on the token | Client requires fixed supply and zero fee; every admin function is a risk and a red flag for token scanners |
| Hard limit enforced in the token itself | The 10B limit is visible in the verified source and cannot be bypassed by a deployment setting |
| Reserve in its own ownerless vault, not in the Safe | Funds in a Safe can be moved by its owners at any time; a time-locked vault makes "locked" verifiable |
| LP minted straight into the lock | No moment where a person holds LP tokens |
| Safe as treasury, PancakeSwap as AMM | Audited, widely used code instead of new code |
| SafeL2 rather than Safe | Emits events for every execution, so the treasury is traceable |
| Non-upgradeable | An upgrade key would undo every guarantee above |
| No TRON in this release | Not in the client's requirements; the network-specific code is isolated (`BscAddresses`, config per chain) if it is added later |
