import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { parseUnits, type Address, type Hex } from "viem";
import {
  dailySummary,
  lockReleaseAlerts,
  poolAlerts,
  safeAlerts,
  stateAlerts,
  transferAlerts,
  type Addresses,
  type Meta,
  type Snapshot,
  type Thresholds,
} from "../src/rules";

const A: Addresses = {
  token: "0x1000000000000000000000000000000000000001",
  reserveAsset: "0x2000000000000000000000000000000000000002",
  pair: "0x3000000000000000000000000000000000000003",
  liquidityLock: "0x4000000000000000000000000000000000000004",
  reserveVault: "0x5000000000000000000000000000000000000005",
  treasury: "0x6000000000000000000000000000000000000006",
};
const ALICE = "0xa11ce00000000000000000000000000000000a11" as Address;
const BOB = "0xb0b0000000000000000000000000000000000b0b" as Address;
const TX = `0x${"ab".repeat(32)}` as Hex;
const META: Meta = {
  symbol: "DOLR",
  decimals: 18,
  reserveSymbol: "USDT",
  reserveDecimals: 18,
  tokenIsToken0: true,
};
const T: Thresholds = {
  largeTransfer: parseUnits("10000000", 18),
  poolDropBps: 2000,
  unlockWarningDays: 30,
  minTreasuryThreshold: 3,
};
const DAY = 86_400n;

function snapshot(overrides: Partial<Snapshot> = {}): Snapshot {
  return {
    blockNumber: 100n,
    timestamp: 1_800_000_000n,
    totalSupply: parseUnits("10000000000", 18),
    treasuryTokens: parseUnits("8000000000", 18),
    reserveBalance: parseUnits("500", 18),
    reserveMinimum: parseUnits("500", 18),
    backingPerToken: 50_000_000_000n,
    reserveRelease: 1_800_000_000n + 365n * DAY,
    liquidityLocked: 1_000_000n,
    liquidityRelease: 1_800_000_000n + 365n * DAY,
    lpSupply: 1_001_000n,
    poolToken: parseUnits("2000000000", 18),
    poolReserveAsset: parseUnits("100", 18),
    treasuryThreshold: 3,
    treasuryOwners: 5,
    treasuryModules: [],
    treasuryGuard: "0x0000000000000000000000000000000000000000",
    codeHashes: { token: "0x01" },
    ...overrides,
  };
}

describe("transferAlerts", () => {
  it("ignores ordinary transfers", () => {
    const alerts = transferAlerts([{ from: ALICE, to: BOB, value: parseUnits("5", 18), txHash: TX }], A, META, T);
    assert.equal(alerts.length, 0);
  });

  it("reports any treasury outflow, critical when large", () => {
    const small = transferAlerts([{ from: A.treasury, to: BOB, value: 1n, txHash: TX }], A, META, T);
    assert.equal(small[0]?.severity, "warning");
    assert.equal(small[0]?.title, "Tokens left the treasury");
    const large = transferAlerts([{ from: A.treasury, to: BOB, value: T.largeTransfer, txHash: TX }], A, META, T);
    assert.equal(large[0]?.severity, "critical");
  });

  it("does not call a liquidity add a sell", () => {
    const alerts = transferAlerts(
      [{ from: ALICE, to: A.pair, value: T.largeTransfer, txHash: TX }],
      A,
      META,
      T,
      new Set([TX]),
    );
    assert.equal(alerts.length, 0);
  });

  it("reports large sells into the pool and large transfers", () => {
    const sell = transferAlerts([{ from: ALICE, to: A.pair, value: T.largeTransfer, txHash: TX }], A, META, T);
    assert.equal(sell[0]?.title, "Large sell into the pool");
    assert.ok(sell[0]?.details.includes("To: PancakeSwap pool"));
    const big = transferAlerts([{ from: ALICE, to: BOB, value: T.largeTransfer, txHash: TX }], A, META, T);
    assert.equal(big[0]?.title, "Large token transfer");
    assert.ok(big[0]?.details.includes("Amount: 10,000,000 DOLR"));
  });
});

describe("poolAlerts", () => {
  it("treats liquidity removal as critical and addition as info", () => {
    const { alerts } = poolAlerts(
      [
        { kind: "burn", amount0: 1n, amount1: 2n, txHash: TX },
        { kind: "mint", amount0: 1n, amount1: 2n, txHash: TX },
      ],
      [],
      undefined,
      META,
      T,
    );
    assert.deepEqual(alerts.map((a) => a.severity), ["critical", "info"]);
  });

  it("warns when the reserve-asset side drops past the threshold", () => {
    const syncs = [
      { reserve0: 1n, reserve1: parseUnits("90", 18), txHash: TX },
      { reserve0: 1n, reserve1: parseUnits("60", 18), txHash: TX },
    ];
    const { alerts, lastReserveAsset } = poolAlerts([], syncs, parseUnits("100", 18), META, T);
    assert.equal(alerts.length, 1, "10% drop is below 20%; 33% drop is reported");
    assert.match(alerts[0]!.title, /dropped 33\.33%/);
    assert.equal(lastReserveAsset, parseUnits("60", 18));
  });

  it("reads the correct side when the token is token1", () => {
    const meta = { ...META, tokenIsToken0: false };
    const { alerts } = poolAlerts(
      [],
      [{ reserve0: parseUnits("50", 18), reserve1: 1n, txHash: TX }],
      parseUnits("100", 18),
      meta,
      T,
    );
    assert.equal(alerts.length, 1);
  });
});

describe("lock and Safe events", () => {
  it("treats lock releases as critical", () => {
    const alerts = lockReleaseAlerts([{ lock: "liquidity", amount: 10n, txHash: TX }], META);
    assert.equal(alerts[0]?.severity, "critical");
    assert.equal(alerts[0]?.title, "Liquidity lock was released");
  });

  it("treats governance changes as critical and executions as info", () => {
    const alerts = safeAlerts([
      { name: "ChangedThreshold", detail: "threshold: 2", txHash: TX },
      { name: "EnabledModule", detail: "module: 0x1", txHash: TX },
      { name: "ExecutionSuccess", detail: "", txHash: TX },
      { name: "ExecutionFailure", detail: "", txHash: TX },
    ]);
    assert.deepEqual(alerts.map((a) => a.severity), ["critical", "critical", "info", "warning"]);
  });
});

describe("stateAlerts", () => {
  it("is quiet for a healthy system", () => {
    assert.deepEqual(stateAlerts(snapshot(), snapshot(), META, T), []);
  });

  it("flags reserve below minimum and any decrease", () => {
    const now = snapshot({ reserveBalance: parseUnits("400", 18) });
    const titles = stateAlerts(now, snapshot(), META, T).map((a) => a.title);
    assert.ok(titles.includes("Reserve is below the declared minimum"));
    assert.ok(titles.includes("Locked reserve decreased"));
  });

  it("flags governance weakening of the treasury", () => {
    const now = snapshot({
      treasuryThreshold: 2,
      treasuryModules: [ALICE],
      treasuryGuard: BOB,
    });
    const titles = stateAlerts(now, snapshot(), META, T).map((a) => a.title);
    assert.ok(titles.includes("Treasury Safe threshold is below policy"));
    assert.ok(titles.includes("Treasury Safe has an enabled module"));
    assert.ok(titles.includes("Treasury Safe has a guard installed"));
  });

  it("flags LP leaving the lock, supply changes and code changes", () => {
    const now = snapshot({ liquidityLocked: 1n, totalSupply: 1n, codeHashes: { token: "0x02" } });
    const titles = stateAlerts(now, snapshot(), META, T).map((a) => a.title);
    assert.ok(titles.includes("Locked LP tokens decreased"));
    assert.ok(titles.includes("Token total supply changed (must be impossible)"));
    assert.ok(titles.includes("Contract code changed: token"));
  });

  it("warns once a day when a lock is about to release", () => {
    const base = snapshot();
    const now = snapshot({ timestamp: base.liquidityRelease - 10n * DAY });
    const soon = stateAlerts(now, base, META, T).filter((a) => a.title.includes("releases in"));
    assert.equal(soon.length, 2);
    assert.equal(soon[0]?.title, "Liquidity lock releases in 10 day(s)");
    const later = stateAlerts(snapshot({ timestamp: now.timestamp + 3600n }), now, META, T);
    assert.equal(later.find((a) => a.title.includes("Liquidity lock"))?.key, soon[0]?.key);
  });
});

describe("dailySummary", () => {
  it("reports the true reserve and backing per token without a market valuation", () => {
    const summary = dailySummary(snapshot(), META);
    assert.ok(summary.details.includes("Locked reserve: 500 USDT (minimum 500 USDT)"));
    assert.ok(summary.details.includes("Backing per token: 0.00000005 USDT"));
    assert.ok(summary.details.includes("Treasury Safe: 3-of-5"));
    assert.ok(summary.details.some((d) => d.startsWith("LP locked: 99.90%")));
  });
});
