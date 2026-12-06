import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { getAddress, parseUnits, type Address } from "viem";
import type { Addresses, Thresholds } from "./rules";

export interface MonitorConfig {
  rpcUrl: string;
  chainId: number;
  network: string;
  explorerUrl: string;
  addresses: Addresses;
  thresholds: Omit<Thresholds, "largeTransfer"> & { largeTransferTokens: string };
  pollIntervalMs: number;
  confirmations: bigint;
  maxBlockRange: bigint;
  startBlock?: bigint;
  stateFile: string;
  telegram?: { botToken: string; chatId: string; apiBase: string };
}

const NETWORKS: Record<number, { name: string; explorer: string; config: string }> = {
  56: { name: "BSC Mainnet", explorer: "https://bscscan.com", config: "config/bsc-mainnet.json" },
  97: {
    name: "BSC Testnet",
    explorer: "https://testnet.bscscan.com",
    config: "config/bsc-testnet.json",
  },
};

type Env = Record<string, string | undefined>;

function required(env: Env, name: string): string {
  const value = env[name];
  if (!value) throw new Error(`${name} is required`);
  return value;
}

function positiveNumber(env: Env, name: string, fallback: number): number {
  const raw = env[name];
  if (raw === undefined || raw === "") return fallback;
  const value = Number(raw);
  if (!Number.isFinite(value) || value <= 0) throw new Error(`${name} must be a positive number`);
  return value;
}

function readJson(path: string): Record<string, unknown> {
  if (!existsSync(path)) throw new Error(`missing ${path}; deploy first or set the addresses`);
  return JSON.parse(readFileSync(path, "utf8")) as Record<string, unknown>;
}

function address(value: unknown, what: string): Address {
  if (typeof value !== "string") throw new Error(`${what} is missing`);
  return getAddress(value);
}

/**
 * Settings come from environment variables; contract addresses default to the deployment
 * manifests in deployments/<chainId>/ so nothing has to be copied by hand.
 */
export function loadConfig(chainId: number, env: Env = process.env, root = process.cwd()): MonitorConfig {
  const network = NETWORKS[chainId];
  if (!network && !env.MONITOR_ALLOW_ANY_CHAIN) {
    throw new Error(`chain ${chainId} is not BSC Mainnet (56) or BSC Testnet (97)`);
  }
  const manifestDir = join(root, env.DEPLOYMENTS_DIR ?? "deployments", String(chainId));
  const system = readJson(join(manifestDir, "system.json"));
  const safe = readJson(join(manifestDir, "safe-treasury.json"));

  let configuredThreshold = 2;
  const configPath = network ? join(root, network.config) : undefined;
  if (configPath && existsSync(configPath)) {
    const cfg = readJson(configPath) as { safes?: { threshold?: number } };
    configuredThreshold = cfg.safes?.threshold ?? configuredThreshold;
  }

  const botToken = env.TELEGRAM_BOT_TOKEN;
  const chatId = env.TELEGRAM_CHAT_ID;
  if ((botToken && !chatId) || (!botToken && chatId)) {
    throw new Error("set both TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID, or neither");
  }

  return {
    rpcUrl: required(env, "RPC_URL"),
    chainId,
    network: network?.name ?? `chain ${chainId}`,
    explorerUrl: env.EXPLORER_URL ?? network?.explorer ?? "",
    addresses: {
      token: address(env.TOKEN_ADDRESS ?? system.token, "token"),
      reserveAsset: address(system.reserveAsset, "reserve asset"),
      pair: address(system.pair, "pair"),
      liquidityLock: address(system.liquidityLock, "liquidity lock"),
      reserveVault: address(system.reserveVault, "reserve vault"),
      treasury: address(env.TREASURY_SAFE ?? safe.address, "treasury Safe"),
    },
    thresholds: {
      largeTransferTokens: env.LARGE_TRANSFER_TOKENS ?? "10000000",
      poolDropBps: Math.round(positiveNumber(env, "POOL_DROP_PERCENT", 20) * 100),
      unlockWarningDays: positiveNumber(env, "UNLOCK_WARNING_DAYS", 30),
      minTreasuryThreshold: positiveNumber(env, "MIN_TREASURY_THRESHOLD", configuredThreshold),
    },
    pollIntervalMs: positiveNumber(env, "POLL_INTERVAL_SECONDS", 30) * 1000,
    confirmations: BigInt(positiveNumber(env, "CONFIRMATIONS", 3)),
    maxBlockRange: BigInt(positiveNumber(env, "MAX_BLOCK_RANGE", 2000)),
    startBlock: env.START_BLOCK ? BigInt(env.START_BLOCK) : undefined,
    stateFile: env.STATE_FILE ?? join(root, "monitor", "state", `${chainId}.json`),
    telegram:
      botToken && chatId
        ? { botToken, chatId, apiBase: env.TELEGRAM_API_BASE ?? "https://api.telegram.org" }
        : undefined,
  };
}

export function largeTransferUnits(config: MonitorConfig, decimals: number): bigint {
  return parseUnits(config.thresholds.largeTransferTokens, decimals);
}
