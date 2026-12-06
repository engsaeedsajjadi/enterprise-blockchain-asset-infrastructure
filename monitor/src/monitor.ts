import { getAddress, keccak256, type Address, type Hex, type PublicClient } from "viem";
import {
  erc20Abi,
  events,
  GUARD_STORAGE_SLOT,
  pairAbi,
  reserveAbi,
  safeAbi,
  SENTINEL,
  vaultAbi,
} from "./abi";
import { largeTransferUnits, type MonitorConfig } from "./config";
import type { Notifier } from "./notify";
import {
  dailySummary,
  lockReleaseAlerts,
  poolAlerts,
  safeAlerts,
  stateAlerts,
  transferAlerts,
  type Alert,
  type Meta,
  type SafeEvent,
  type SafeEventName,
  type Snapshot,
  type Thresholds,
} from "./rules";
import { saveState, type MonitorState } from "./state";

const SAFE_EVENTS: { name: SafeEventName; event: (typeof events)[keyof typeof events] }[] = [
  { name: "AddedOwner", event: events.addedOwner },
  { name: "RemovedOwner", event: events.removedOwner },
  { name: "ChangedThreshold", event: events.changedThreshold },
  { name: "EnabledModule", event: events.enabledModule },
  { name: "DisabledModule", event: events.disabledModule },
  { name: "ChangedGuard", event: events.changedGuard },
  { name: "ChangedFallbackHandler", event: events.changedFallbackHandler },
  { name: "ExecutionSuccess", event: events.executionSuccess },
  { name: "ExecutionFailure", event: events.executionFailure },
];

const RPC_FAILURE_ALERT_AFTER = 5;

export class Monitor {
  private meta?: Meta;
  private thresholds?: Thresholds;

  constructor(
    private readonly config: MonitorConfig,
    private readonly client: PublicClient,
    private readonly notifier: Notifier,
    private readonly state: MonitorState,
  ) {}

  /** Reads token metadata once and confirms the RPC is on the configured chain. */
  async init(): Promise<void> {
    const chainId = await this.client.getChainId();
    if (chainId !== this.config.chainId) {
      throw new Error(`RPC is on chain ${chainId}, expected ${this.config.chainId}`);
    }
    const a = this.config.addresses;
    const [symbol, decimals, reserveSymbol, reserveDecimals, token0] = await Promise.all([
      this.client.readContract({ address: a.token, abi: erc20Abi, functionName: "symbol" }),
      this.client.readContract({ address: a.token, abi: erc20Abi, functionName: "decimals" }),
      this.client.readContract({ address: a.reserveAsset, abi: erc20Abi, functionName: "symbol" }),
      this.client.readContract({ address: a.reserveAsset, abi: erc20Abi, functionName: "decimals" }),
      this.client.readContract({ address: a.pair, abi: pairAbi, functionName: "token0" }),
    ]);
    this.meta = {
      symbol,
      decimals,
      reserveSymbol,
      reserveDecimals,
      tokenIsToken0: getAddress(token0) === getAddress(a.token),
    };
    this.thresholds = {
      largeTransfer: largeTransferUnits(this.config, decimals),
      poolDropBps: this.config.thresholds.poolDropBps,
      unlockWarningDays: this.config.thresholds.unlockWarningDays,
      minTreasuryThreshold: this.config.thresholds.minTreasuryThreshold,
    };
  }

  /** One polling round: new events up to the confirmed head, then a state check. */
  async tick(): Promise<Alert[]> {
    const sent: Alert[] = [];
    try {
      const head = (await this.client.getBlockNumber()) - this.config.confirmations;
      if (this.state.lastBlock === undefined) {
        this.state.lastBlock = (this.config.startBlock ?? head + 1n) - 1n;
        // Persist the starting point at once so a restart never skips the blocks after it.
        saveState(this.config.stateFile, this.state);
      }
      let cursor: bigint = this.state.lastBlock;
      while (cursor < head) {
        const from: bigint = cursor + 1n;
        const end: bigint = from + this.config.maxBlockRange - 1n;
        const to: bigint = head < end ? head : end;
        sent.push(...(await this.dispatch(await this.eventAlerts(from, to))));
        this.state.lastBlock = to;
        cursor = to;
        saveState(this.config.stateFile, this.state);
      }

      // Right after deployment the confirmed block can predate the contracts: wait quietly.
      const deployed = await this.client.getCode({
        address: this.config.addresses.reserveVault,
        blockNumber: head,
      });
      if (!deployed) {
        console.log(`contracts not yet deployed at confirmed block ${head}; waiting`);
        return sent;
      }

      const snapshot = await this.snapshot(head);
      const alerts = stateAlerts(snapshot, this.state.snapshot, this.meta!, this.thresholds!);
      alerts.push(dailySummary(snapshot, this.meta!));
      sent.push(...(await this.dispatch(alerts)));
      this.state.snapshot = snapshot;
      this.state.consecutiveFailures = 0;
      saveState(this.config.stateFile, this.state);
    } catch (error) {
      this.state.consecutiveFailures += 1;
      saveState(this.config.stateFile, this.state);
      console.error(`monitor round failed (${this.state.consecutiveFailures}):`, error);
      if (this.state.consecutiveFailures === RPC_FAILURE_ALERT_AFTER) {
        sent.push(
          ...(await this.dispatch([
            {
              severity: "warning",
              key: `rpc-failing:${Date.now()}`,
              title: "Monitor cannot read the blockchain or send alerts",
              details: [`${RPC_FAILURE_ALERT_AFTER} consecutive failed rounds; check the RPC and Telegram.`],
            },
          ]).catch(() => [])),
        );
      }
    }
    return sent;
  }

  private async eventAlerts(fromBlock: bigint, toBlock: bigint): Promise<Alert[]> {
    const a = this.config.addresses;
    const range = { fromBlock, toBlock };
    const [transfers, mints, burns, syncs, liquidityReleases, reserveReleases, ...safeLogs] =
      await Promise.all([
        this.client.getLogs({ address: a.token, event: events.transfer, ...range }),
        this.client.getLogs({ address: a.pair, event: events.pairMint, ...range }),
        this.client.getLogs({ address: a.pair, event: events.pairBurn, ...range }),
        this.client.getLogs({ address: a.pair, event: events.pairSync, ...range }),
        this.client.getLogs({ address: a.liquidityLock, event: events.released, ...range }),
        this.client.getLogs({ address: a.reserveVault, event: events.released, ...range }),
        ...SAFE_EVENTS.map((s) =>
          this.client.getLogs({ address: a.treasury, event: s.event, ...range }),
        ),
      ]);

    const alerts: Alert[] = [];
    const liquidityTxs = new Set<Hex>(
      [...mints, ...burns].map((l) => l.transactionHash as Hex),
    );
    alerts.push(
      ...transferAlerts(
        transfers.map((l) => ({
          from: l.args.from as Address,
          to: l.args.to as Address,
          value: l.args.value as bigint,
          txHash: l.transactionHash as Hex,
        })),
        a,
        this.meta!,
        this.thresholds!,
        liquidityTxs,
      ),
    );

    const pairEvents = [
      ...mints.map((l) => ({ kind: "mint" as const, log: l })),
      ...burns.map((l) => ({ kind: "burn" as const, log: l })),
    ].map(({ kind, log }) => ({
      kind,
      amount0: log.args.amount0 as bigint,
      amount1: log.args.amount1 as bigint,
      txHash: log.transactionHash as Hex,
    }));
    const pool = poolAlerts(
      pairEvents,
      syncs.map((l) => ({
        reserve0: l.args.reserve0 as bigint,
        reserve1: l.args.reserve1 as bigint,
        txHash: l.transactionHash as Hex,
      })),
      this.state.lastPoolReserveAsset,
      this.meta!,
      this.thresholds!,
    );
    alerts.push(...pool.alerts);
    this.state.lastPoolReserveAsset = pool.lastReserveAsset;

    alerts.push(
      ...lockReleaseAlerts(
        [
          ...liquidityReleases.map((l) => ({ lock: "liquidity" as const, log: l })),
          ...reserveReleases.map((l) => ({ lock: "reserve" as const, log: l })),
        ].map(({ lock, log }) => ({
          lock,
          amount: log.args.amount as bigint,
          txHash: log.transactionHash as Hex,
        })),
        this.meta!,
      ),
    );

    const safeEvents: SafeEvent[] = [];
    safeLogs.forEach((logs, i) => {
      const name = SAFE_EVENTS[i]!.name;
      for (const log of logs) {
        const args = (log as { args: Record<string, unknown> }).args;
        const detail = Object.entries(args)
          .filter(([key]) => key !== "payment")
          .map(([key, value]) => `${key}: ${String(value)}`)
          .join(", ");
        safeEvents.push({ name, detail, txHash: log.transactionHash as Hex });
      }
    });
    alerts.push(...safeAlerts(safeEvents));
    return alerts;
  }

  private async snapshot(blockNumber: bigint): Promise<Snapshot> {
    const a = this.config.addresses;
    const at = { blockNumber };
    const read = <T>(address: Address, abi: readonly unknown[], functionName: string, args: unknown[] = []) =>
      this.client.readContract({ address, abi, functionName, args, ...at } as never) as Promise<T>;

    const [block, totalSupply, treasuryTokens, reserveBalance, reserveMinimum, backingPerToken] =
      await Promise.all([
        this.client.getBlock(at),
        read<bigint>(a.token, erc20Abi, "totalSupply"),
        read<bigint>(a.token, erc20Abi, "balanceOf", [a.treasury]),
        read<bigint>(a.reserveVault, reserveAbi, "reserveBalance"),
        read<bigint>(a.reserveVault, reserveAbi, "minimumReserve"),
        read<bigint>(a.reserveVault, reserveAbi, "backingPerToken"),
      ]);
    const [reserveRelease, liquidityLocked, liquidityRelease, lpSupply, reserves] = await Promise.all([
      read<bigint>(a.reserveVault, vaultAbi, "releaseTime"),
      read<bigint>(a.liquidityLock, vaultAbi, "lockedBalance"),
      read<bigint>(a.liquidityLock, vaultAbi, "releaseTime"),
      read<bigint>(a.pair, pairAbi, "totalSupply"),
      read<readonly [bigint, bigint, number]>(a.pair, pairAbi, "getReserves"),
    ]);
    const [threshold, owners, modules, guardRaw] = await Promise.all([
      read<bigint>(a.treasury, safeAbi, "getThreshold"),
      read<readonly Address[]>(a.treasury, safeAbi, "getOwners"),
      read<readonly [readonly Address[], Address]>(a.treasury, safeAbi, "getModulesPaginated", [SENTINEL, 10n]),
      read<Hex>(a.treasury, safeAbi, "getStorageAt", [GUARD_STORAGE_SLOT, 1n]),
    ]);

    const codeHashes: Record<string, Hex> = {};
    for (const [name, address] of Object.entries(a)) {
      const code = await this.client.getCode({ address, ...at });
      codeHashes[name] = code ? keccak256(code) : "0x";
    }

    const [r0, r1] = reserves;
    return {
      blockNumber,
      timestamp: block.timestamp,
      totalSupply,
      treasuryTokens,
      reserveBalance,
      reserveMinimum,
      backingPerToken,
      reserveRelease,
      liquidityLocked,
      liquidityRelease,
      lpSupply,
      poolToken: this.meta!.tokenIsToken0 ? r0 : r1,
      poolReserveAsset: this.meta!.tokenIsToken0 ? r1 : r0,
      treasuryThreshold: Number(threshold),
      treasuryOwners: owners.length,
      treasuryModules: [...modules[0]],
      treasuryGuard: getAddress(`0x${guardRaw.slice(-40)}`),
      codeHashes,
    };
  }

  /**
   * Sends alerts not sent before. If any send fails it throws after trying the rest, so the
   * round does not advance and the unsent alerts are retried; sent ones are not repeated.
   */
  private async dispatch(alerts: Alert[]): Promise<Alert[]> {
    const sent: Alert[] = [];
    let failed = 0;
    for (const alert of alerts) {
      if (this.state.sentKeys.includes(alert.key)) continue;
      try {
        await this.notifier.send(alert);
        this.state.sentKeys.push(alert.key);
        sent.push(alert);
      } catch (error) {
        failed += 1;
        console.error(`could not send "${alert.title}":`, error);
      }
    }
    if (failed > 0) {
      saveState(this.config.stateFile, this.state);
      throw new Error(`${failed} alert(s) not delivered; retrying next round`);
    }
    return sent;
  }
}
