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

export interface DashboardData {
  network: NetworkSummary;
  status: NetworkStatus;
  message: string | null;
  observedChainId: number | null;
  blockNumber: string | null;
  token: {
    address: string;
    name: string;
    symbol: string;
    decimals: number;
    totalSupply: string;
    maxSupply: string;
    totalMinted: string;
    totalBurned: string;
    paused: boolean;
    wallet: {
      address: string;
      balance: string;
      isDefaultAdmin: boolean;
      isMinter: boolean;
      isPauser: boolean;
    } | null;
  } | null;
  treasury: {
    address: string;
    tokenBalance: string;
    nativeBalance: string;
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
