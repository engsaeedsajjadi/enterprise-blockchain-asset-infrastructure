export type NetworkKey = "bsc-testnet" | "bsc-mainnet";

export type NetworkStatus =
  | "unconfigured"
  | "rpc-only"
  | "ready"
  | "chain-mismatch"
  | "contract-unavailable"
  | "degraded";

export interface NetworkSummary {
  key: NetworkKey;
  name: string;
  chainId: number;
  nativeCurrency: string;
  explorerUrl: string;
  configured: {
    rpc: boolean;
    token: boolean;
    treasury: boolean;
    reserveVault: boolean;
    liquidityLock: boolean;
  };
  writesEnabled: boolean;
}

export interface TransferLog {
  transactionHash: string;
  blockNumber: string;
  from: string;
  to: string;
  value: string;
}

/** All amounts are base-unit integers as decimal strings; times are unix seconds. */
export interface DashboardData {
  network: NetworkSummary;
  status: NetworkStatus;
  message: string | null;
  observedChainId: number | null;
  blockNumber: string | null;
  chainTime: string | null;
  token: {
    address: string;
    name: string;
    symbol: string;
    decimals: number;
    totalSupply: string;
    maxSupply: string;
    wallet: { address: string; balance: string } | null;
  } | null;
  treasury: {
    address: string;
    tokenBalance: string;
    nativeBalance: string;
    reserveAssetBalance: string | null;
    threshold: number | null;
    owners: number | null;
  } | null;
  reserve: {
    vault: string;
    asset: string;
    assetSymbol: string;
    assetDecimals: number;
    balance: string;
    minimum: string;
    meetsMinimum: boolean;
    backingPerToken: string;
    releaseTime: string;
  } | null;
  liquidity: {
    pair: string;
    lock: string;
    lpSupply: string;
    lpLocked: string;
    lockedShareBps: number;
    releaseTime: string;
    poolToken: string;
    poolReserveAsset: string;
  } | null;
  history: {
    status: "available" | "unavailable" | "not-configured";
    lookbackBlocks: string;
    fromBlock: string | null;
    toBlock: string | null;
    message: string | null;
    items: TransferLog[];
  };
}
