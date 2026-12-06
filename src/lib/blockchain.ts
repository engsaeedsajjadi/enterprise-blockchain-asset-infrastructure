import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import {
  createPublicClient,
  formatUnits,
  getAddress,
  http,
  isAddress,
  parseAbi,
  parseAbiItem,
  type Address,
  type PublicClient,
} from "viem";
import { bsc, bscTestnet } from "viem/chains";
import type { DashboardData, NetworkKey, NetworkSummary } from "@/lib/dashboard-types";

const tokenAbi = parseAbi([
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function totalSupply() view returns (uint256)",
  "function MAX_SUPPLY() view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
]);
const vaultAbi = parseAbi([
  "function lockedToken() view returns (address)",
  "function lockedBalance() view returns (uint256)",
  "function releaseTime() view returns (uint64)",
]);
const reserveAbi = parseAbi([
  "function report() view returns (uint256 reserve, uint256 minimum, bool meetsMinimum, uint256 tokenSupply, uint256 perToken, uint64 unlocksAt)",
]);
const pairAbi = parseAbi([
  "function token0() view returns (address)",
  "function totalSupply() view returns (uint256)",
  "function getReserves() view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast)",
]);
const safeAbi = parseAbi([
  "function getThreshold() view returns (uint256)",
  "function getOwners() view returns (address[])",
]);
const transferEvent = parseAbiItem(
  "event Transfer(address indexed from, address indexed to, uint256 value)",
);

const historyLookback = BigInt(2_000);
const historyLimit = 12;
const timeoutMs = 12_000;

type Addresses = {
  token: Address | null;
  treasury: Address | null;
  reserveVault: Address | null;
  liquidityLock: Address | null;
};

type RuntimeNetwork = {
  summary: NetworkSummary;
  chain: typeof bsc | typeof bscTestnet;
  rpcUrl: string;
  addresses: Addresses;
};

function toAddress(value: unknown): Address | null {
  if (typeof value !== "string" || !isAddress(value.trim())) return null;
  return getAddress(value.trim());
}

/** Reads a deployment manifest written by the scripts, if present. */
function manifest(chainId: number, file: string): Record<string, unknown> {
  const dir = process.env.DEPLOYMENTS_DIR ?? "deployments";
  const path = join(process.cwd(), dir, String(chainId), `${file}.json`);
  if (!existsSync(path)) return {};
  try {
    return JSON.parse(readFileSync(path, "utf8")) as Record<string, unknown>;
  } catch {
    return {};
  }
}

/** Environment variable first, then the deployment manifest. */
function resolveAddresses(prefix: "BSC_TESTNET" | "BSC_MAINNET", chainId: number): Addresses {
  const system = manifest(chainId, "system");
  const safe = manifest(chainId, "safe-treasury");
  const env = (name: string) => process.env[`${prefix}_${name}`]?.trim() || undefined;
  return {
    token: toAddress(env("TOKEN_ADDRESS") ?? system.token),
    treasury: toAddress(env("TREASURY_ADDRESS") ?? safe.address),
    reserveVault: toAddress(env("RESERVE_VAULT_ADDRESS") ?? system.reserveVault),
    liquidityLock: toAddress(env("LIQUIDITY_LOCK_ADDRESS") ?? system.liquidityLock),
  };
}

function getRuntimeNetwork(key: NetworkKey): RuntimeNetwork {
  const testnet = key === "bsc-testnet";
  const prefix = testnet ? "BSC_TESTNET" : "BSC_MAINNET";
  const chainId = testnet ? 97 : 56;
  const rpcUrl = process.env[`${prefix}_RPC_URL`]?.trim() ?? "";
  const addresses = resolveAddresses(prefix, chainId);
  return {
    summary: {
      key,
      name: testnet ? "BNB Smart Chain Testnet" : "BNB Smart Chain Mainnet",
      chainId,
      nativeCurrency: testnet ? "tBNB" : "BNB",
      explorerUrl: testnet ? "https://testnet.bscscan.com" : "https://bscscan.com",
      configured: {
        rpc: Boolean(rpcUrl),
        token: Boolean(addresses.token),
        treasury: Boolean(addresses.treasury),
        reserveVault: Boolean(addresses.reserveVault),
        liquidityLock: Boolean(addresses.liquidityLock),
      },
      writesEnabled: testnet || process.env.ALLOW_MAINNET_WRITES === "true",
    },
    chain: testnet ? bscTestnet : bsc,
    rpcUrl,
    addresses,
  };
}

export function getNetworkSummaries(): NetworkSummary[] {
  return [getRuntimeNetwork("bsc-testnet").summary, getRuntimeNetwork("bsc-mainnet").summary];
}

function emptyHistory(
  status: DashboardData["history"]["status"],
  message: string | null = null,
): DashboardData["history"] {
  return {
    status,
    lookbackBlocks: historyLookback.toString(),
    fromBlock: null,
    toBlock: null,
    message,
    items: [],
  };
}

async function readReserve(client: PublicClient, vault: Address): Promise<DashboardData["reserve"]> {
  const [asset, report] = await Promise.all([
    client.readContract({ address: vault, abi: vaultAbi, functionName: "lockedToken" }),
    client.readContract({ address: vault, abi: reserveAbi, functionName: "report" }),
  ]);
  const [assetSymbol, assetDecimals] = await Promise.all([
    client.readContract({ address: asset, abi: tokenAbi, functionName: "symbol" }),
    client.readContract({ address: asset, abi: tokenAbi, functionName: "decimals" }),
  ]);
  const [reserve, minimum, meetsMinimum, , perToken, unlocksAt] = report;
  return {
    vault,
    asset,
    assetSymbol,
    assetDecimals,
    balance: reserve.toString(),
    minimum: minimum.toString(),
    meetsMinimum,
    backingPerToken: perToken.toString(),
    releaseTime: unlocksAt.toString(),
  };
}

async function readLiquidity(
  client: PublicClient,
  lock: Address,
  token: Address,
): Promise<DashboardData["liquidity"]> {
  const [pair, lpLocked, releaseTime] = await Promise.all([
    client.readContract({ address: lock, abi: vaultAbi, functionName: "lockedToken" }),
    client.readContract({ address: lock, abi: vaultAbi, functionName: "lockedBalance" }),
    client.readContract({ address: lock, abi: vaultAbi, functionName: "releaseTime" }),
  ]);
  const [token0, lpSupply, reserves] = await Promise.all([
    client.readContract({ address: pair, abi: pairAbi, functionName: "token0" }),
    client.readContract({ address: pair, abi: pairAbi, functionName: "totalSupply" }),
    client.readContract({ address: pair, abi: pairAbi, functionName: "getReserves" }),
  ]);
  const tokenIs0 = getAddress(token0) === getAddress(token);
  const [r0, r1] = reserves;
  return {
    pair,
    lock,
    lpSupply: lpSupply.toString(),
    lpLocked: lpLocked.toString(),
    lockedShareBps: lpSupply > BigInt(0) ? Number((lpLocked * BigInt(10_000)) / lpSupply) : 0,
    releaseTime: releaseTime.toString(),
    poolToken: (tokenIs0 ? r0 : r1).toString(),
    poolReserveAsset: (tokenIs0 ? r1 : r0).toString(),
  };
}

export async function readDashboard(
  key: NetworkKey,
  walletAddress?: Address,
): Promise<DashboardData> {
  const runtime = getRuntimeNetwork(key);
  const { token: tokenAddress, treasury, reserveVault, liquidityLock } = runtime.addresses;
  const base: DashboardData = {
    network: runtime.summary,
    status: "unconfigured",
    message: null,
    observedChainId: null,
    blockNumber: null,
    chainTime: null,
    token: null,
    treasury: null,
    reserve: null,
    liquidity: null,
    history: emptyHistory("not-configured"),
  };

  if (!runtime.rpcUrl) {
    base.message = "Configure the server-side RPC URL to read live chain state.";
    return base;
  }

  const client = createPublicClient({
    chain: runtime.chain,
    transport: http(runtime.rpcUrl, { timeout: timeoutMs, retryCount: 1 }),
  }) as PublicClient;
  const [observedChainId, block] = await Promise.all([client.getChainId(), client.getBlock()]);
  const blockNumber = block.number;
  base.observedChainId = observedChainId;
  base.blockNumber = blockNumber.toString();
  base.chainTime = block.timestamp.toString();

  if (observedChainId !== runtime.summary.chainId) {
    base.status = "chain-mismatch";
    base.message = `The configured RPC reports chain ${observedChainId}; expected ${runtime.summary.chainId}.`;
    base.history = emptyHistory("unavailable", "Chain ID mismatch; event reads were skipped.");
    return base;
  }

  if (!tokenAddress) {
    base.status = "rpc-only";
    base.message = "RPC is connected. Deploy the system or configure the token address to read metrics.";
    return base;
  }

  try {
    const [name, symbol, decimals, totalSupply, maxSupply] = await Promise.all([
      client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "name" }),
      client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "symbol" }),
      client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "decimals" }),
      client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "totalSupply" }),
      client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "MAX_SUPPLY" }),
    ]);
    base.token = {
      address: tokenAddress,
      name,
      symbol,
      decimals,
      totalSupply: totalSupply.toString(),
      maxSupply: maxSupply.toString(),
      wallet: null,
    };
  } catch {
    base.status = "contract-unavailable";
    base.message = "The configured address did not respond as the fixed-supply token.";
    base.history = emptyHistory("unavailable", "Token interface could not be read.");
    return base;
  }

  const problems: string[] = [];

  if (walletAddress) {
    try {
      const balance = await client.readContract({
        address: tokenAddress,
        abi: tokenAbi,
        functionName: "balanceOf",
        args: [walletAddress],
      });
      base.token.wallet = { address: walletAddress, balance: balance.toString() };
    } catch {
      problems.push("wallet balance");
    }
  }

  if (reserveVault) {
    try {
      base.reserve = await readReserve(client, reserveVault);
    } catch {
      problems.push("reserve vault");
    }
  }

  if (liquidityLock) {
    try {
      base.liquidity = await readLiquidity(client, liquidityLock, tokenAddress);
    } catch {
      problems.push("liquidity lock");
    }
  }

  if (treasury) {
    try {
      const [tokenBalance, nativeBalance, reserveAssetBalance] = await Promise.all([
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "balanceOf", args: [treasury] }),
        client.getBalance({ address: treasury }),
        base.reserve
          ? client.readContract({
              address: base.reserve.asset as Address,
              abi: tokenAbi,
              functionName: "balanceOf",
              args: [treasury],
            })
          : Promise.resolve(null),
      ]);
      let threshold: number | null = null;
      let owners: number | null = null;
      try {
        const [t, o] = await Promise.all([
          client.readContract({ address: treasury, abi: safeAbi, functionName: "getThreshold" }),
          client.readContract({ address: treasury, abi: safeAbi, functionName: "getOwners" }),
        ]);
        threshold = Number(t);
        owners = o.length;
      } catch {
        problems.push("Safe threshold");
      }
      base.treasury = {
        address: treasury,
        tokenBalance: tokenBalance.toString(),
        nativeBalance: nativeBalance.toString(),
        reserveAssetBalance: reserveAssetBalance === null ? null : reserveAssetBalance.toString(),
        threshold,
        owners,
      };
    } catch {
      problems.push("treasury balances");
    }
  }

  const fromBlock = blockNumber > historyLookback ? blockNumber - historyLookback : BigInt(0);
  try {
    const logs = await client.getLogs({
      address: tokenAddress,
      event: transferEvent,
      fromBlock,
      toBlock: blockNumber,
      strict: true,
    });
    base.history = {
      status: "available",
      lookbackBlocks: historyLookback.toString(),
      fromBlock: fromBlock.toString(),
      toBlock: blockNumber.toString(),
      message: `Showing up to ${historyLimit} transfers from the last ${historyLookback.toString()} blocks. This is not a complete ledger.`,
      items: logs.slice(-historyLimit).reverse().map((log) => ({
        transactionHash: log.transactionHash ?? "",
        blockNumber: log.blockNumber?.toString() ?? "",
        from: log.args.from,
        to: log.args.to,
        value: log.args.value.toString(),
      })),
    };
  } catch {
    base.history = emptyHistory(
      "unavailable",
      "The configured RPC could not return the bounded Transfer event range.",
    );
  }

  base.status = problems.length ? "degraded" : "ready";
  base.message = problems.length ? `Could not read: ${problems.join(", ")}.` : null;
  return base;
}

export function normalizeWalletAddress(value: string): Address | null {
  return toAddress(value);
}

export function parseNetworkKey(value: string | null): NetworkKey | null {
  if (value === "bsc-testnet" || value === "bsc-mainnet") return value;
  return null;
}

export function formatOnChainAmount(value: string, decimals: number): string {
  return formatUnits(BigInt(value), decimals);
}
