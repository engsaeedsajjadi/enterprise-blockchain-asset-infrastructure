import { formatUnits, getAddress, type Address, type Hex } from "viem";

export type Severity = "critical" | "warning" | "info";

export interface Alert {
  severity: Severity;
  /** Stable identifier used to avoid repeating the same alert. */
  key: string;
  title: string;
  details: string[];
  txHash?: Hex;
}

export interface Addresses {
  token: Address;
  reserveAsset: Address;
  pair: Address;
  liquidityLock: Address;
  reserveVault: Address;
  treasury: Address;
}

export interface Meta {
  symbol: string;
  decimals: number;
  reserveSymbol: string;
  reserveDecimals: number;
  /** True when the token is token0 of the pair (reserve0 is the token side). */
  tokenIsToken0: boolean;
}

export interface Thresholds {
  /** Token base units at or above which a transfer is reported as large. */
  largeTransfer: bigint;
  /** Drop of the pool's reserve-asset side, in basis points, that triggers a warning. */
  poolDropBps: number;
  /** Days before a lock's release time at which a warning is sent. */
  unlockWarningDays: number;
  /** Minimum Safe threshold the treasury must keep. */
  minTreasuryThreshold: number;
}

export interface TransferEvent {
  from: Address;
  to: Address;
  value: bigint;
  txHash: Hex;
}

export interface PairEvent {
  kind: "mint" | "burn";
  amount0: bigint;
  amount1: bigint;
  txHash: Hex;
}

export interface SyncEvent {
  reserve0: bigint;
  reserve1: bigint;
  txHash: Hex;
}

export interface LockReleaseEvent {
  lock: "liquidity" | "reserve";
  amount: bigint;
  txHash: Hex;
}

export type SafeEventName =
  | "AddedOwner"
  | "RemovedOwner"
  | "ChangedThreshold"
  | "EnabledModule"
  | "DisabledModule"
  | "ChangedGuard"
  | "ChangedFallbackHandler"
  | "ExecutionSuccess"
  | "ExecutionFailure";

export interface SafeEvent {
  name: SafeEventName;
  detail: string;
  txHash: Hex;
}

export interface Snapshot {
  blockNumber: bigint;
  timestamp: bigint;
  totalSupply: bigint;
  treasuryTokens: bigint;
  reserveBalance: bigint;
  reserveMinimum: bigint;
  backingPerToken: bigint;
  reserveRelease: bigint;
  liquidityLocked: bigint;
  liquidityRelease: bigint;
  lpSupply: bigint;
  poolToken: bigint;
  poolReserveAsset: bigint;
  treasuryThreshold: number;
  treasuryOwners: number;
  treasuryModules: Address[];
  treasuryGuard: Address;
  codeHashes: Record<string, Hex>;
}

const ZERO = "0x0000000000000000000000000000000000000000";
const DAY = 86_400n;

function same(a: string, b: string): boolean {
  return getAddress(a) === getAddress(b);
}

function amount(value: bigint, decimals: number, symbol: string): string {
  const [whole = "0", fraction = ""] = formatUnits(value, decimals).split(".");
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const trimmed = fraction.slice(0, 6).replace(/0+$/, "");
  return `${grouped}${trimmed ? `.${trimmed}` : ""} ${symbol}`;
}

function label(address: Address, a: Addresses): string {
  if (same(address, a.treasury)) return "treasury Safe";
  if (same(address, a.pair)) return "PancakeSwap pool";
  if (same(address, a.liquidityLock)) return "liquidity lock";
  if (same(address, a.reserveVault)) return "reserve vault";
  return address;
}

/**
 * Large transfers, large sells into the pool and every movement out of the treasury.
 * Transfers into or out of the pool inside a liquidity add/remove transaction are not trades;
 * the pool alerts report those, so they are skipped here.
 */
export function transferAlerts(
  transfers: TransferEvent[],
  a: Addresses,
  m: Meta,
  t: Thresholds,
  liquidityTxs: ReadonlySet<Hex> = new Set(),
): Alert[] {
  const alerts: Alert[] = [];
  for (const e of transfers) {
    const value = amount(e.value, m.decimals, m.symbol);
    const route = [`From: ${label(e.from, a)}`, `To: ${label(e.to, a)}`, `Amount: ${value}`];
    const large = e.value >= t.largeTransfer;
    const touchesPool = same(e.to, a.pair) || same(e.from, a.pair);
    if (touchesPool && liquidityTxs.has(e.txHash)) continue;
    if (same(e.from, a.treasury)) {
      alerts.push({
        severity: large ? "critical" : "warning",
        key: `treasury-out:${e.txHash}:${e.to}:${e.value}`,
        title: "Tokens left the treasury",
        details: route,
        txHash: e.txHash,
      });
    } else if (same(e.to, a.pair) && large) {
      alerts.push({
        severity: "warning",
        key: `large-sell:${e.txHash}:${e.from}:${e.value}`,
        title: "Large sell into the pool",
        details: route,
        txHash: e.txHash,
      });
    } else if (large) {
      alerts.push({
        severity: "warning",
        key: `large-transfer:${e.txHash}:${e.from}:${e.to}:${e.value}`,
        title: "Large token transfer",
        details: route,
        txHash: e.txHash,
      });
    }
  }
  return alerts;
}

/** Liquidity added or removed, and sharp drops of the pool's reserve-asset side. */
export function poolAlerts(
  pairEvents: PairEvent[],
  syncs: SyncEvent[],
  previousReserveAsset: bigint | undefined,
  m: Meta,
  t: Thresholds,
): { alerts: Alert[]; lastReserveAsset: bigint | undefined } {
  const alerts: Alert[] = [];
  for (const e of pairEvents) {
    const tokenSide = m.tokenIsToken0 ? e.amount0 : e.amount1;
    const assetSide = m.tokenIsToken0 ? e.amount1 : e.amount0;
    const details = [
      amount(tokenSide, m.decimals, m.symbol),
      amount(assetSide, m.reserveDecimals, m.reserveSymbol),
    ];
    alerts.push(
      e.kind === "burn"
        ? {
            severity: "critical",
            key: `liquidity-removed:${e.txHash}`,
            title: "Liquidity was removed from the pool",
            details,
            txHash: e.txHash,
          }
        : {
            severity: "info",
            key: `liquidity-added:${e.txHash}`,
            title: "Liquidity was added to the pool",
            details,
            txHash: e.txHash,
          },
    );
  }

  let last = previousReserveAsset;
  for (const s of syncs) {
    const current = m.tokenIsToken0 ? s.reserve1 : s.reserve0;
    if (last !== undefined && last > 0n && current < last) {
      const dropBps = Number(((last - current) * 10_000n) / last);
      if (dropBps >= t.poolDropBps) {
        alerts.push({
          severity: "warning",
          key: `pool-drop:${s.txHash}`,
          title: `Pool ${m.reserveSymbol} side dropped ${(dropBps / 100).toFixed(2)}%`,
          details: [
            `Before: ${amount(last, m.reserveDecimals, m.reserveSymbol)}`,
            `After: ${amount(current, m.reserveDecimals, m.reserveSymbol)}`,
          ],
          txHash: s.txHash,
        });
      }
    }
    last = current;
  }
  return { alerts, lastReserveAsset: last };
}

export function lockReleaseAlerts(events: LockReleaseEvent[], m: Meta): Alert[] {
  return events.map((e) => ({
    severity: "critical" as const,
    key: `released:${e.lock}:${e.txHash}`,
    title: e.lock === "liquidity" ? "Liquidity lock was released" : "Reserve lock was released",
    details: [
      e.lock === "liquidity"
        ? `LP tokens released: ${formatUnits(e.amount, 18)}`
        : `Reserve released: ${amount(e.amount, m.reserveDecimals, m.reserveSymbol)}`,
    ],
    txHash: e.txHash,
  }));
}

const SAFE_CRITICAL: SafeEventName[] = [
  "AddedOwner",
  "RemovedOwner",
  "ChangedThreshold",
  "EnabledModule",
  "DisabledModule",
  "ChangedGuard",
  "ChangedFallbackHandler",
];

const SAFE_TITLES: Record<SafeEventName, string> = {
  AddedOwner: "Treasury Safe owner added",
  RemovedOwner: "Treasury Safe owner removed",
  ChangedThreshold: "Treasury Safe threshold changed",
  EnabledModule: "Module enabled on the treasury Safe",
  DisabledModule: "Module disabled on the treasury Safe",
  ChangedGuard: "Treasury Safe guard changed",
  ChangedFallbackHandler: "Treasury Safe fallback handler changed",
  ExecutionSuccess: "Treasury Safe executed a transaction",
  ExecutionFailure: "Treasury Safe transaction failed",
};

export function safeAlerts(events: SafeEvent[]): Alert[] {
  return events.map((e) => ({
    severity: SAFE_CRITICAL.includes(e.name)
      ? ("critical" as const)
      : e.name === "ExecutionFailure"
        ? ("warning" as const)
        : ("info" as const),
    key: `safe:${e.name}:${e.txHash}:${e.detail}`,
    title: SAFE_TITLES[e.name],
    details: e.detail ? [e.detail] : [],
    txHash: e.txHash,
  }));
}

/** Checks of current on-chain state, compared with the previous snapshot where it matters. */
export function stateAlerts(
  now: Snapshot,
  previous: Snapshot | undefined,
  m: Meta,
  t: Thresholds,
): Alert[] {
  const alerts: Alert[] = [];
  const day = now.timestamp / DAY;

  if (now.reserveBalance < now.reserveMinimum) {
    alerts.push({
      severity: "critical",
      key: `reserve-below-minimum:${day}`,
      title: "Reserve is below the declared minimum",
      details: [
        `Reserve: ${amount(now.reserveBalance, m.reserveDecimals, m.reserveSymbol)}`,
        `Minimum: ${amount(now.reserveMinimum, m.reserveDecimals, m.reserveSymbol)}`,
      ],
    });
  }
  if (previous && now.reserveBalance < previous.reserveBalance) {
    alerts.push({
      severity: "critical",
      key: `reserve-decreased:${now.blockNumber}`,
      title: "Locked reserve decreased",
      details: [
        `Before: ${amount(previous.reserveBalance, m.reserveDecimals, m.reserveSymbol)}`,
        `Now: ${amount(now.reserveBalance, m.reserveDecimals, m.reserveSymbol)}`,
      ],
    });
  }
  if (previous && now.liquidityLocked < previous.liquidityLocked) {
    alerts.push({
      severity: "critical",
      key: `lp-lock-decreased:${now.blockNumber}`,
      title: "Locked LP tokens decreased",
      details: [
        `Before: ${formatUnits(previous.liquidityLocked, 18)} LP`,
        `Now: ${formatUnits(now.liquidityLocked, 18)} LP`,
      ],
    });
  }
  if (now.totalSupply !== (previous?.totalSupply ?? now.totalSupply)) {
    alerts.push({
      severity: "critical",
      key: `supply-changed:${now.blockNumber}`,
      title: "Token total supply changed (must be impossible)",
      details: [`Before: ${previous?.totalSupply}`, `Now: ${now.totalSupply}`],
    });
  }
  if (now.treasuryThreshold < t.minTreasuryThreshold) {
    alerts.push({
      severity: "critical",
      key: `threshold-low:${day}`,
      title: "Treasury Safe threshold is below policy",
      details: [`Threshold: ${now.treasuryThreshold} (minimum ${t.minTreasuryThreshold})`],
    });
  }
  if (now.treasuryModules.length > 0) {
    alerts.push({
      severity: "critical",
      key: `modules:${day}`,
      title: "Treasury Safe has an enabled module",
      details: now.treasuryModules.map((x) => `Module: ${x}`),
    });
  }
  if (!same(now.treasuryGuard, ZERO)) {
    alerts.push({
      severity: "critical",
      key: `guard:${day}`,
      title: "Treasury Safe has a guard installed",
      details: [`Guard: ${now.treasuryGuard}`],
    });
  }
  if (previous) {
    for (const [name, hash] of Object.entries(now.codeHashes)) {
      const before = previous.codeHashes[name];
      if (before && before !== hash) {
        alerts.push({
          severity: "critical",
          key: `code-changed:${name}:${now.blockNumber}`,
          title: `Contract code changed: ${name}`,
          details: [`Before: ${before}`, `Now: ${hash}`],
        });
      }
    }
  }
  for (const [lock, release] of [
    ["Liquidity", now.liquidityRelease],
    ["Reserve", now.reserveRelease],
  ] as const) {
    const remaining = release - now.timestamp;
    if (remaining > 0n && remaining <= BigInt(t.unlockWarningDays) * DAY) {
      alerts.push({
        severity: "warning",
        key: `unlock-soon:${lock}:${day}`,
        title: `${lock} lock releases in ${Number(remaining / DAY)} day(s)`,
        details: [`Release time: ${new Date(Number(release) * 1000).toISOString()}`],
      });
    }
  }
  return alerts;
}

/** Daily status message: the true reserve and lock state, with no market valuation. */
export function dailySummary(now: Snapshot, m: Meta): Alert {
  const lockedShare =
    now.lpSupply > 0n ? Number((now.liquidityLocked * 10_000n) / now.lpSupply) / 100 : 0;
  const days = (release: bigint) =>
    release > now.timestamp ? `${Number((release - now.timestamp) / DAY)} days left` : "released";
  return {
    severity: "info",
    key: `summary:${now.timestamp / DAY}`,
    title: "Daily status",
    details: [
      `Total supply: ${amount(now.totalSupply, m.decimals, m.symbol)}`,
      `Treasury: ${amount(now.treasuryTokens, m.decimals, m.symbol)}`,
      `Locked reserve: ${amount(now.reserveBalance, m.reserveDecimals, m.reserveSymbol)} (minimum ${amount(now.reserveMinimum, m.reserveDecimals, m.reserveSymbol)})`,
      `Backing per token: ${formatUnits(now.backingPerToken, m.reserveDecimals)} ${m.reserveSymbol}`,
      `Pool: ${amount(now.poolToken, m.decimals, m.symbol)} / ${amount(now.poolReserveAsset, m.reserveDecimals, m.reserveSymbol)}`,
      `LP locked: ${lockedShare.toFixed(2)}% (${days(now.liquidityRelease)})`,
      `Reserve lock: ${days(now.reserveRelease)}`,
      `Treasury Safe: ${now.treasuryThreshold}-of-${now.treasuryOwners}`,
    ],
  };
}
