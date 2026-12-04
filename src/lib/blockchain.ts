import {
  createPublicClient,
  formatUnits,
  getAddress,
  isAddress,
  keccak256,
  parseAbi,
  parseAbiItem,
  stringToHex,
  http,
  zeroHash,
  type Address,
} from "viem";
import { bsc, bscTestnet } from "viem/chains";
import type { DashboardData, NetworkKey, NetworkSummary } from "@/lib/dashboard-types";

const tokenAbi = parseAbi([
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function totalSupply() view returns (uint256)",
  "function maxSupply() view returns (uint256)",
  "function totalMinted() view returns (uint256)",
  "function totalBurned() view returns (uint256)",
  "function paused() view returns (bool)",
  "function balanceOf(address account) view returns (uint256)",
  "function hasRole(bytes32 role, address account) view returns (bool)",
  "event Transfer(address indexed from, address indexed to, uint256 value)",
]);

const transferEvent = parseAbiItem(
  "event Transfer(address indexed from, address indexed to, uint256 value)",
);
// OpenZeppelin defines DEFAULT_ADMIN_ROLE as bytes32(0), not as a keccak256 hash of its name.
const roleIds = {
  admin: zeroHash,
  minter: keccak256(stringToHex("MINTER_ROLE")),
  pauser: keccak256(stringToHex("PAUSER_ROLE")),
};
const historyLookback = BigInt(2_000);
const historyLimit = 12;
const timeoutMs = 12_000;

type RuntimeNetwork = {
  summary: NetworkSummary;
  chain: typeof bsc | typeof bscTestnet;
  rpcUrl: string;
  tokenAddress: Address | null;
  treasuryAddress: Address | null;
};

function toAddress(value: string | undefined): Address | null {
  if (!value?.trim() || !isAddress(value.trim())) return null;
  try {
    return getAddress(value.trim());
  } catch {
    return null;
  }
}

function getRuntimeNetwork(key: NetworkKey): RuntimeNetwork {
  if (key === "bsc-testnet") {
    const rpcUrl = process.env.BSC_TESTNET_RPC_URL?.trim() ?? "";
    const rawToken = process.env.BSC_TESTNET_TOKEN_ADDRESS?.trim() ?? "";
    const rawTreasury = process.env.BSC_TESTNET_TREASURY_ADDRESS?.trim() ?? "";
    return {
      summary: {
        key,
        name: "BNB Smart Chain Testnet",
        chainId: 97,
        nativeCurrency: "tBNB",
        explorerUrl: "https://testnet.bscscan.com",
        configured: { rpc: Boolean(rpcUrl), token: Boolean(rawToken), treasury: Boolean(rawTreasury) },
        writesEnabled: true,
      },
      chain: bscTestnet,
      rpcUrl,
      tokenAddress: toAddress(rawToken),
      treasuryAddress: toAddress(rawTreasury),
    };
  }

  const rpcUrl = process.env.BSC_MAINNET_RPC_URL?.trim() ?? "";
  const rawToken = process.env.BSC_MAINNET_TOKEN_ADDRESS?.trim() ?? "";
  const rawTreasury = process.env.BSC_MAINNET_TREASURY_ADDRESS?.trim() ?? "";
  return {
    summary: {
      key,
      name: "BNB Smart Chain Mainnet",
      chainId: 56,
      nativeCurrency: "BNB",
      explorerUrl: "https://bscscan.com",
      configured: { rpc: Boolean(rpcUrl), token: Boolean(rawToken), treasury: Boolean(rawTreasury) },
      writesEnabled: process.env.ALLOW_MAINNET_WRITES === "true",
    },
    chain: bsc,
    rpcUrl,
    tokenAddress: toAddress(rawToken),
    treasuryAddress: toAddress(rawTreasury),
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

export async function readDashboard(
  key: NetworkKey,
  walletAddress?: Address,
): Promise<DashboardData> {
  const runtime = getRuntimeNetwork(key);
  const base: DashboardData = {
    network: runtime.summary,
    status: "unconfigured",
    message: null,
    observedChainId: null,
    blockNumber: null,
    token: null,
    treasury: null,
    history: emptyHistory("not-configured"),
  };

  if (!runtime.rpcUrl) {
    base.message = "Configure the server-side RPC URL to read live chain state.";
    return base;
  }

  if (runtime.summary.configured.token && !runtime.tokenAddress) {
    base.status = "contract-unavailable";
    base.message = "The configured token address is not a valid EVM address.";
    return base;
  }

  if (runtime.summary.configured.treasury && !runtime.treasuryAddress) {
    base.message = "The treasury address is invalid; token reads can continue without treasury data.";
  }

  const client = createPublicClient({
    chain: runtime.chain,
    transport: http(runtime.rpcUrl, { timeout: timeoutMs, retryCount: 1 }),
  });
  const [observedChainId, blockNumber] = await Promise.all([
    client.getChainId(),
    client.getBlockNumber(),
  ]);
  base.observedChainId = observedChainId;
  base.blockNumber = blockNumber.toString();

  if (observedChainId !== runtime.summary.chainId) {
    base.status = "chain-mismatch";
    base.message = `The configured RPC reports chain ${observedChainId}; expected ${runtime.summary.chainId}.`;
    base.history = emptyHistory("unavailable", "Chain ID mismatch; event reads were skipped.");
    return base;
  }

  if (!runtime.summary.configured.token) {
    base.status = "rpc-only";
    base.message = "RPC is connected. Configure a deployed token address to read token metrics.";
    return base;
  }

  const tokenAddress = runtime.tokenAddress;
  if (!tokenAddress) {
    base.status = "contract-unavailable";
    base.message = "Token configuration is invalid.";
    return base;
  }

  let metadata: {
    name: string;
    symbol: string;
    decimals: number;
    totalSupply: bigint;
    maxSupply: bigint;
    totalMinted: bigint;
    totalBurned: bigint;
    paused: boolean;
  };

  try {
    const [name, symbol, decimals, totalSupply, maxSupply, totalMinted, totalBurned, paused] =
      await Promise.all([
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "name" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "symbol" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "decimals" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "totalSupply" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "maxSupply" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "totalMinted" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "totalBurned" }),
        client.readContract({ address: tokenAddress, abi: tokenAbi, functionName: "paused" }),
      ]);
    metadata = {
      name,
      symbol,
      decimals,
      totalSupply,
      maxSupply,
      totalMinted,
      totalBurned,
      paused,
    };
  } catch {
    base.status = "contract-unavailable";
    base.message = "The configured address did not respond to the expected token interface.";
    base.history = emptyHistory("unavailable", "Token interface could not be read.");
    return base;
  }

  let wallet: NonNullable<DashboardData["token"]>["wallet"] = null;
  if (walletAddress) {
    try {
      const [balance, isDefaultAdmin, isMinter, isPauser] = await Promise.all([
        client.readContract({
          address: tokenAddress,
          abi: tokenAbi,
          functionName: "balanceOf",
          args: [walletAddress],
        }),
        client.readContract({
          address: tokenAddress,
          abi: tokenAbi,
          functionName: "hasRole",
          args: [roleIds.admin, walletAddress],
        }),
        client.readContract({
          address: tokenAddress,
          abi: tokenAbi,
          functionName: "hasRole",
          args: [roleIds.minter, walletAddress],
        }),
        client.readContract({
          address: tokenAddress,
          abi: tokenAbi,
          functionName: "hasRole",
          args: [roleIds.pauser, walletAddress],
        }),
      ]);
      wallet = {
        address: walletAddress,
        balance: balance.toString(),
        isDefaultAdmin,
        isMinter,
        isPauser,
      };
    } catch {
      base.message = "Token state is available, but wallet balance/role reads failed.";
    }
  }

  base.token = {
    address: tokenAddress,
    name: metadata.name,
    symbol: metadata.symbol,
    decimals: metadata.decimals,
    totalSupply: metadata.totalSupply.toString(),
    maxSupply: metadata.maxSupply.toString(),
    totalMinted: metadata.totalMinted.toString(),
    totalBurned: metadata.totalBurned.toString(),
    paused: metadata.paused,
    wallet,
  };

  if (runtime.summary.configured.treasury && runtime.treasuryAddress) {
    try {
      const [tokenBalance, nativeBalance] = await Promise.all([
        client.readContract({
          address: tokenAddress,
          abi: tokenAbi,
          functionName: "balanceOf",
          args: [runtime.treasuryAddress],
        }),
        client.getBalance({ address: runtime.treasuryAddress }),
      ]);
      base.treasury = {
        address: runtime.treasuryAddress,
        tokenBalance: tokenBalance.toString(),
        nativeBalance: nativeBalance.toString(),
      };
    } catch {
      base.message = "Token state is available, but treasury balances could not be read.";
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

  base.status = "ready";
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
