import { parseAbi, parseAbiItem } from "viem";

/** Events watched on each contract. Safe signatures are from Safe v1.4.1 (SafeL2). */
export const events = {
  transfer: parseAbiItem("event Transfer(address indexed from, address indexed to, uint256 value)"),
  pairMint: parseAbiItem("event Mint(address indexed sender, uint256 amount0, uint256 amount1)"),
  pairBurn: parseAbiItem(
    "event Burn(address indexed sender, uint256 amount0, uint256 amount1, address indexed to)",
  ),
  pairSync: parseAbiItem("event Sync(uint112 reserve0, uint112 reserve1)"),
  released: parseAbiItem("event Released(address indexed beneficiary, uint256 amount)"),
  addedOwner: parseAbiItem("event AddedOwner(address indexed owner)"),
  removedOwner: parseAbiItem("event RemovedOwner(address indexed owner)"),
  changedThreshold: parseAbiItem("event ChangedThreshold(uint256 threshold)"),
  enabledModule: parseAbiItem("event EnabledModule(address indexed module)"),
  disabledModule: parseAbiItem("event DisabledModule(address indexed module)"),
  changedGuard: parseAbiItem("event ChangedGuard(address indexed guard)"),
  changedFallbackHandler: parseAbiItem("event ChangedFallbackHandler(address indexed handler)"),
  executionSuccess: parseAbiItem("event ExecutionSuccess(bytes32 indexed txHash, uint256 payment)"),
  executionFailure: parseAbiItem("event ExecutionFailure(bytes32 indexed txHash, uint256 payment)"),
} as const;

export const erc20Abi = parseAbi([
  "function balanceOf(address) view returns (uint256)",
  "function totalSupply() view returns (uint256)",
  "function decimals() view returns (uint8)",
  "function symbol() view returns (string)",
]);

export const pairAbi = parseAbi([
  "function token0() view returns (address)",
  "function getReserves() view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast)",
  "function totalSupply() view returns (uint256)",
]);

export const vaultAbi = parseAbi([
  "function lockedBalance() view returns (uint256)",
  "function releaseTime() view returns (uint64)",
]);

export const reserveAbi = parseAbi([
  "function reserveBalance() view returns (uint256)",
  "function minimumReserve() view returns (uint256)",
  "function backingPerToken() view returns (uint256)",
]);

export const safeAbi = parseAbi([
  "function getThreshold() view returns (uint256)",
  "function getOwners() view returns (address[])",
  "function getModulesPaginated(address start, uint256 pageSize) view returns (address[] array, address next)",
  "function getStorageAt(uint256 offset, uint256 length) view returns (bytes)",
]);

/** Safe v1.4.1 storage slot of the transaction guard. */
export const GUARD_STORAGE_SLOT =
  0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8n;
export const SENTINEL = "0x0000000000000000000000000000000000000001" as const;
