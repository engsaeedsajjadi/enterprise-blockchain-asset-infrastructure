"use client";

import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import {
  encodeFunctionData,
  formatUnits,
  getAddress,
  isAddress,
  keccak256,
  parseAbi,
  parseUnits,
  stringToHex,
} from "viem";
import type { DashboardData, NetworkKey, NetworkSummary, TransferLog } from "@/lib/dashboard-types";

type WalletProvider = {
  request: (args: { method: string; params?: unknown }) => Promise<unknown>;
  on?: (event: string, listener: (value: unknown) => void) => void;
  removeListener?: (event: string, listener: (value: unknown) => void) => void;
  disconnect?: () => Promise<void>;
};

declare global {
  interface Window {
    ethereum?: WalletProvider;
  }
}

type Section = "overview" | "token" | "treasury" | "activity" | "multisig" | "access" | "networks";
type Theme = "dark" | "light";
type WalletKind = "injected" | null;
type ActionKind = "transfer" | "mint" | "burn" | "approve" | "pause" | "unpause" | "grant" | "revoke";
type ActionState = "idle" | "submitting" | "pending" | "success" | "error";
type ActionResult = { state: ActionState; message: string; hash?: string };

const ZERO_ADDRESS = "0x0000000000000000000000000000000000000000";
const roleLabels = {
  DEFAULT_ADMIN_ROLE: "Default administrator",
  MINTER_ROLE: "Minter",
  PAUSER_ROLE: "Emergency pauser",
} as const;
const tokenWriteAbi = parseAbi([
  "function transfer(address to, uint256 value) returns (bool)",
  "function approve(address spender, uint256 value) returns (bool)",
  "function mint(address to, uint256 amount)",
  "function burn(uint256 value)",
  "function pause()",
  "function unpause()",
  "function grantRole(bytes32 role, address account)",
  "function revokeRole(bytes32 role, address account)",
]);

const sections: { id: Section; label: string; icon: string; group: string }[] = [
  { id: "overview", label: "Overview", icon: "overview", group: "Workspace" },
  { id: "token", label: "Token", icon: "token", group: "Workspace" },
  { id: "treasury", label: "Treasury", icon: "treasury", group: "Workspace" },
  { id: "activity", label: "Activity", icon: "activity", group: "Workspace" },
  { id: "multisig", label: "Multisig", icon: "multisig", group: "Control plane" },
  { id: "access", label: "Access control", icon: "access", group: "Control plane" },
  { id: "networks", label: "Networks", icon: "network", group: "Control plane" },
];

function Icon({ name, size = 18 }: { name: string; size?: number }) {
  const shapes: Record<string, ReactNode> = {
    overview: <><rect x="3.5" y="3.5" width="7" height="7" rx="1.5" /><rect x="13.5" y="3.5" width="7" height="7" rx="1.5" /><rect x="3.5" y="13.5" width="7" height="7" rx="1.5" /><rect x="13.5" y="13.5" width="7" height="7" rx="1.5" /></>,
    token: <><path d="M12 3.3c-4.8 0-8.7 2-8.7 4.5s3.9 4.5 8.7 4.5 8.7-2 8.7-4.5-3.9-4.5-8.7-4.5Z" /><path d="M3.3 7.8v4.4c0 2.5 3.9 4.5 8.7 4.5 1.6 0 3.1-.2 4.4-.7M3.3 12.2v4c0 2.5 3.9 4.5 8.7 4.5 1.4 0 2.7-.2 3.9-.5" /><path d="m18.2 15 .7 1.7 1.7.7-1.7.7-.7 1.7-.7-1.7-1.7-.7 1.7-.7.7-1.7Z" /></>,
    treasury: <><path d="M3 9.5 12 4l9 5.5" /><path d="M5 10v8m4-8v8m6-8v8m4-8v8M3.5 20h17" /><path d="M2.5 9.5h19" /></>,
    activity: <><path d="M3 12h4l2.5-6 5 12 2.5-6h4" /><path d="M4 4.5h16" /></>,
    multisig: <><rect x="4" y="10" width="16" height="11" rx="2" /><path d="M8 10V7a4 4 0 0 1 8 0v3m-4 4v3" /></>,
    access: <><circle cx="9" cy="8" r="3.5" /><path d="M2.8 20c.5-3.1 2.7-5 6.2-5 1.3 0 2.4.3 3.3.8M16 14.5l1.5 1.5 3.5-3.5" /></>,
    network: <><circle cx="12" cy="12" r="8.5" /><path d="M3.8 12h16.4M12 3.5c2.2 2.3 3.2 5.1 3.2 8.5s-1 6.2-3.2 8.5c-2.2-2.3-3.2-5.1-3.2-8.5s1-6.2 3.2-8.5Z" /></>,
    wallet: <><rect x="3" y="5" width="18" height="15" rx="3" /><path d="M3 9h18m-5 4h2" /><path d="M6 5V4a2 2 0 0 1 2-2h9" /></>,
    moon: <path d="M20.3 15.4A8.5 8.5 0 0 1 8.6 3.7 8.7 8.7 0 1 0 20.3 15.4Z" />,
    sun: <><circle cx="12" cy="12" r="4" /><path d="M12 2v2m0 16v2M4.9 4.9l1.4 1.4m11.4 11.4 1.4 1.4M2 12h2m16 0h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" /></>,
    menu: <><path d="M4 6h16M4 12h16M4 18h16" /></>,
    close: <><path d="m6 6 12 12M18 6 6 18" /></>,
    chevron: <path d="m7 10 5 5 5-5" />,
    copy: <><rect x="8" y="8" width="12" height="12" rx="2" /><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3" /></>,
    external: <><path d="M14 4h6v6m0-6-9 9" /><path d="M18 13v5a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h5" /></>,
    refresh: <><path d="M20 7v5h-5M4 17v-5h5" /><path d="M5.7 9a7 7 0 0 1 11.8-2L20 12M4 12l2.5 5a7 7 0 0 0 11.8-2" /></>,
    arrow: <><path d="M5 12h14m-6-6 6 6-6 6" /></>,
    send: <><path d="m21 3-7.2 18-3.7-7.1L3 10.2 21 3Z" /><path d="m10.1 13.9 4.7-4.7" /></>,
    receive: <><path d="M12 3v13m-5-5 5 5 5-5" /><path d="M5 17v3h14v-3" /></>,
    pause: <><path d="M8 5v14m8-14v14" /></>,
    play: <path d="m8 5 11 7-11 7V5Z" />,
    burn: <><path d="M12 22c4.2 0 7-2.8 7-6.6 0-2.5-1.4-4.8-4.1-7.4-.2 2.3-1.4 3.5-2.7 3.9.5-3.8-.5-6.4-3.7-9.4.2 4.4-1.1 6.8-3.2 9.3-1.6 1.9-2.3 3.7-2.3 5.5C3 19.3 6.7 22 12 22Z" /><path d="M9 18c.5-1.6 1.5-2.7 3-3.7.6 1.5 1.1 2.3 2 3.1" /></>,
    mint: <><circle cx="12" cy="12" r="8.5" /><path d="M12 8v8m-4-4h8" /></>,
    check: <path d="m5 12 4 4L19 6" />,
    alert: <><path d="M12 3 2.8 20h18.4L12 3Z" /><path d="M12 9v4m0 3h.01" /></>,
    shield: <><path d="M12 3 20 6v5c0 5-3.4 8.4-8 10-4.6-1.6-8-5-8-10V6l8-3Z" /><path d="m9 12 2 2 4-4" /></>,
    search: <><circle cx="10.8" cy="10.8" r="6.8" /><path d="m16 16 4.5 4.5" /></>,
    settings: <><circle cx="12" cy="12" r="3" /><path d="m19.4 15 .1.1 1.2 1-1.2 2.1-1.5-.5a7.8 7.8 0 0 1-1.7 1l-.3 1.6h-2.4l-.3-1.6a7.8 7.8 0 0 1-1.7-1l-1.5.5-1.2-2.1 1.2-1a7.4 7.4 0 0 1 0-2l-1.2-1 1.2-2.1 1.5.5a7.8 7.8 0 0 1 1.7-1l.3-1.6h2.4l.3 1.6a7.8 7.8 0 0 1 1.7 1l1.5-.5 1.2 2.1-1.2 1a7.4 7.4 0 0 1 0 2Z" /></>,
  };

  return (
    <svg
      aria-hidden="true"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      {shapes[name] ?? <circle cx="12" cy="12" r="8" />}
    </svg>
  );
}

function formatAmount(raw: string | null | undefined, decimals = 18, precision = 4) {
  if (raw === null || raw === undefined) return "—";
  try {
    const formatted = formatUnits(BigInt(raw), decimals);
    const [integer, fraction = ""] = formatted.split(".");
    const grouped = new Intl.NumberFormat("en-US").format(BigInt(integer));
    const trimmed = fraction.slice(0, precision).replace(/0+$/, "");
    return trimmed ? `${grouped}.${trimmed}` : grouped;
  } catch {
    return "—";
  }
}

function shortAddress(value: string, left = 6, right = 4) {
  return `${value.slice(0, left)}…${value.slice(-right)}`;
}

function chainHex(key: NetworkKey) {
  return key === "bsc-mainnet" ? "0x38" : "0x61";
}

function parseChain(value: unknown): number | null {
  try {
    if (typeof value === "number") return value;
    if (typeof value === "string") return Number(BigInt(value));
  } catch {
    return null;
  }
  return null;
}

function errorText(error: unknown) {
  if (error instanceof Error) return error.message;
  if (typeof error === "object" && error !== null && "message" in error) {
    const message = (error as { message?: unknown }).message;
    if (typeof message === "string") return message;
  }
  return "The wallet request could not be completed.";
}

function MetricCard({
  label,
  value,
  detail,
  icon,
  accent,
}: {
  label: string;
  value: string;
  detail: string;
  icon: string;
  accent?: string;
}) {
  return (
    <article className="metric-card">
      <div className="metric-topline">
        <span className="metric-label">{label}</span>
        <span className={`metric-icon ${accent ?? ""}`}><Icon name={icon} size={17} /></span>
      </div>
      <div className="metric-value" title={value}>{value}</div>
      <div className="metric-detail"><span className="metric-dot" />{detail}</div>
    </article>
  );
}

function PanelTitle({ eyebrow, title, action }: { eyebrow?: string; title: string; action?: ReactNode }) {
  return (
    <div className="panel-title-row">
      <div>
        {eyebrow ? <div className="eyebrow">{eyebrow}</div> : null}
        <h2>{title}</h2>
      </div>
      {action}
    </div>
  );
}

function TransferTable({
  items,
  decimals,
  symbol,
  explorerUrl,
}: {
  items: TransferLog[];
  decimals: number;
  symbol: string;
  explorerUrl: string;
}) {
  if (!items.length) return null;
  return (
    <div className="table-scroll">
      <table className="data-table">
        <thead>
          <tr><th>Event</th><th>From / To</th><th>Amount</th><th>Block</th><th aria-label="Explorer link" /></tr>
        </thead>
        <tbody>
          {items.map((item, index) => {
            const isMint = item.from.toLowerCase() === ZERO_ADDRESS;
            const isBurn = item.to.toLowerCase() === ZERO_ADDRESS;
            const label = isMint ? "Mint" : isBurn ? "Burn" : "Transfer";
            const party = isMint ? item.to : isBurn ? item.from : item.to;
            return (
              <tr key={`${item.transactionHash}-${index}`}>
                <td><span className={`event-pill ${isMint ? "event-mint" : isBurn ? "event-burn" : ""}`}>{label}</span></td>
                <td>
                  <div className="address-stack">
                    <span className="address-main">{shortAddress(party)}</span>
                    <span className="address-caption">{isMint ? "Issued to" : isBurn ? "Burned from" : `From ${shortAddress(item.from, 4, 3)}`}</span>
                  </div>
                </td>
                <td className="amount-cell">{formatAmount(item.value, decimals)} <span>{symbol}</span></td>
                <td className="block-cell">#{Number(item.blockNumber).toLocaleString("en-US")}</td>
                <td>
                  {item.transactionHash ? (
                    <a className="table-link" href={`${explorerUrl}/tx/${item.transactionHash}`} target="_blank" rel="noreferrer" aria-label="View transaction in explorer">
                      <Icon name="external" size={15} />
                    </a>
                  ) : <span className="muted">—</span>}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}

function EmptyState({ icon, title, detail }: { icon: string; title: string; detail: string }) {
  return (
    <div className="empty-state">
      <div className="empty-icon"><Icon name={icon} size={20} /></div>
      <div className="empty-title">{title}</div>
      <p>{detail}</p>
    </div>
  );
}

export function DashboardApp() {
  const [network, setNetwork] = useState<NetworkKey>("bsc-testnet");
  const [dashboard, setDashboard] = useState<DashboardData | null>(null);
  const [networkSummaries, setNetworkSummaries] = useState<NetworkSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [apiError, setApiError] = useState<string | null>(null);
  const [walletAddress, setWalletAddress] = useState<string | null>(null);
  const [walletChainId, setWalletChainId] = useState<number | null>(null);
  const [walletKind, setWalletKind] = useState<WalletKind>(null);
  const [connecting, setConnecting] = useState(false);
  const [walletMenuOpen, setWalletMenuOpen] = useState(false);
  const [activeSection, setActiveSection] = useState<Section>("overview");
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [theme, setTheme] = useState<Theme>("dark");
  const [actionKind, setActionKind] = useState<ActionKind | null>(null);
  const [actionForm, setActionForm] = useState({ target: "", amount: "", role: "MINTER_ROLE" });
  const [actionResult, setActionResult] = useState<ActionResult>({ state: "idle", message: "" });
  const [toast, setToast] = useState<string | null>(null);
  const activeProvider = useRef<WalletProvider | null>(null);

  const loadDashboard = useCallback(async (quiet = false) => {
    if (!quiet) setLoading(true);
    setApiError(null);
    try {
      const query = new URLSearchParams({ network });
      if (walletAddress) query.set("address", walletAddress);
      const response = await fetch(`/api/v1/dashboard?${query.toString()}`, { cache: "no-store" });
      const result = (await response.json()) as DashboardData & { error?: string };
      if (!response.ok) throw new Error(result.error ?? "Unable to load chain data.");
      setDashboard(result);
    } catch (error) {
      setDashboard(null);
      setApiError(errorText(error));
    } finally {
      if (!quiet) setLoading(false);
    }
  }, [network, walletAddress]);

  useEffect(() => {
    // Defer the first load so state updates happen outside the effect body.
    const initial = window.setTimeout(() => void loadDashboard(), 0);
    const timer = window.setInterval(() => void loadDashboard(true), 45_000);
    return () => {
      window.clearTimeout(initial);
      window.clearInterval(timer);
    };
  }, [loadDashboard]);

  useEffect(() => {
    let cancelled = false;
    void fetch("/api/v1/networks", { cache: "no-store" })
      .then((response) => response.json())
      .then((result: { networks?: NetworkSummary[] }) => {
        if (!cancelled && Array.isArray(result.networks)) setNetworkSummaries(result.networks);
      })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);

  useEffect(() => {
    // Restore the saved theme after hydration; storage can be unavailable in private modes.
    const timer = window.setTimeout(() => {
      try {
        const saved = window.localStorage.getItem("atlas-theme");
        if (saved === "light" || saved === "dark") setTheme(saved);
      } catch {
        // Keep the default theme.
      }
    }, 0);
    return () => window.clearTimeout(timer);
  }, []);

  const toggleTheme = useCallback(() => {
    setTheme((current) => {
      const next: Theme = current === "dark" ? "light" : "dark";
      try {
        window.localStorage.setItem("atlas-theme", next);
      } catch {
        // Preference is not persisted when storage is unavailable.
      }
      return next;
    });
  }, []);

  useEffect(() => {
    const provider = activeProvider.current;
    if (!provider?.on) return;
    const onAccountsChanged = (value: unknown) => {
      if (!Array.isArray(value) || typeof value[0] !== "string" || !isAddress(value[0])) {
        setWalletAddress(null);
        setWalletChainId(null);
        activeProvider.current = null;
        setWalletKind(null);
        return;
      }
      setWalletAddress(getAddress(value[0]));
    };
    const onChainChanged = (value: unknown) => setWalletChainId(parseChain(value));
    provider.on("accountsChanged", onAccountsChanged);
    provider.on("chainChanged", onChainChanged);
    return () => {
      provider.removeListener?.("accountsChanged", onAccountsChanged);
      provider.removeListener?.("chainChanged", onChainChanged);
    };
  }, [walletKind]);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 5_500);
    return () => window.clearTimeout(timer);
  }, [toast]);

  const currentSummary = useMemo(
    () => networkSummaries.find((item) => item.key === network) ?? dashboard?.network ?? null,
    [networkSummaries, network, dashboard],
  );
  const expectedChainId = currentSummary?.chainId ?? (network === "bsc-mainnet" ? 56 : 97);
  const connectedToSelected = walletChainId === expectedChainId;
  const dashboardMatchesSelectedNetwork = Boolean(
    dashboard && dashboard.network.key === network && dashboard.observedChainId === expectedChainId,
  );
  const mainnetLocked = network === "bsc-mainnet" && !(currentSummary?.writesEnabled ?? false);
  const canSign = Boolean(
    walletAddress &&
    connectedToSelected &&
    dashboardMatchesSelectedNetwork &&
    dashboard?.token &&
    dashboard.status === "ready" &&
    !mainnetLocked,
  );
  const walletRoles = dashboard?.token?.wallet;
  const pageTitle = sections.find((item) => item.id === activeSection)?.label ?? "Overview";

  const notify = (message: string) => setToast(message);

  async function connectWallet() {
    setConnecting(true);
    setWalletMenuOpen(false);
    try {
      const provider = window.ethereum;
      if (!provider) {
        throw new Error("No injected EVM provider was detected. Open this page in a compatible wallet browser or connect an EIP-1193 provider.");
      }
      const accounts = await provider.request({ method: "eth_requestAccounts" });
      if (!Array.isArray(accounts) || typeof accounts[0] !== "string" || !isAddress(accounts[0])) {
        throw new Error("The wallet did not return a valid EVM account.");
      }
      const chain = await provider.request({ method: "eth_chainId" });
      activeProvider.current = provider;
      setWalletAddress(getAddress(accounts[0]));
      setWalletChainId(parseChain(chain));
      setWalletKind("injected");
      notify("Wallet connected");
    } catch (error) {
      notify(errorText(error));
    } finally {
      setConnecting(false);
    }
  }

  function disconnectWallet() {
    activeProvider.current = null;
    setWalletAddress(null);
    setWalletChainId(null);
    setWalletKind(null);
    setWalletMenuOpen(false);
    notify("Wallet disconnected from this dashboard");
  }

  async function switchWalletNetwork() {
    const provider = activeProvider.current;
    if (!provider) {
      notify("Connect a wallet before requesting a network switch.");
      return;
    }
    try {
      await provider.request({
        method: "wallet_switchEthereumChain",
        params: [{ chainId: chainHex(network) }],
      });
      const chain = await provider.request({ method: "eth_chainId" });
      setWalletChainId(parseChain(chain));
      notify(`Wallet switched to ${currentSummary?.name ?? "the selected network"}`);
    } catch (error) {
      const text = errorText(error);
      if (text.includes("4902") || text.toLowerCase().includes("unrecognized chain")) {
        notify("Add the selected BNB network using the official BNB Chain documentation, then retry.");
      } else {
        notify(text);
      }
    }
  }

  function openAction(kind: ActionKind) {
    setActionKind(kind);
    setActionForm({ target: "", amount: "", role: "MINTER_ROLE" });
    setActionResult({ state: "idle", message: "" });
  }

  function closeAction() {
    if (actionResult.state === "submitting") return;
    setActionKind(null);
    setActionResult({ state: "idle", message: "" });
  }

  async function submitAction(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!actionKind) return;
    const provider = activeProvider.current;
    const token = dashboard?.token;
    if (!provider || !walletAddress || !dashboard || !token) {
      setActionResult({ state: "error", message: "Connect a wallet and configure a deployed token first." });
      return;
    }
    if (!dashboardMatchesSelectedNetwork || dashboard.network.key !== network) {
      setActionResult({ state: "error", message: "The displayed contract data belongs to a different network. Wait for the selected network to finish loading." });
      return;
    }
    if (!connectedToSelected) {
      setActionResult({ state: "error", message: "The connected wallet is on the wrong network. Switch networks before signing." });
      return;
    }
    if (mainnetLocked) {
      setActionResult({ state: "error", message: "Mainnet writes are locked by server policy. No transaction was sent." });
      return;
    }
    if (dashboard?.status !== "ready") {
      setActionResult({ state: "error", message: "The configured token could not be verified through the selected RPC." });
      return;
    }

    try {
      const activeChainId = parseChain(await provider.request({ method: "eth_chainId" }));
      if (activeChainId !== expectedChainId) {
        throw new Error("The wallet network changed before signing. Switch back to the selected network and retry.");
      }
      if (dashboard.network.key !== network || dashboard.observedChainId !== expectedChainId) {
        throw new Error("The selected network data changed before signing. Refresh and review the transaction again.");
      }
      setActionResult({ state: "submitting", message: "Review the request in your wallet. No key leaves the wallet." });
      let data: `0x${string}`;
      const amount = () => {
        if (!actionForm.amount.trim()) throw new Error("Enter an amount in token display units.");
        const parsed = parseUnits(actionForm.amount.trim(), token.decimals);
        if (parsed <= BigInt(0)) throw new Error("Amount must be greater than zero.");
        return parsed;
      };
      const target = () => {
        if (!actionForm.target.trim() || !isAddress(actionForm.target.trim())) throw new Error("Enter a valid EVM address.");
        const normalized = getAddress(actionForm.target.trim());
        if (normalized.toLowerCase() === ZERO_ADDRESS) throw new Error("The zero address is not a valid operation target.");
        return normalized;
      };

      switch (actionKind) {
        case "transfer":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "transfer", args: [target(), amount()] });
          break;
        case "mint":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "mint", args: [target(), amount()] });
          break;
        case "burn":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "burn", args: [amount()] });
          break;
        case "approve":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "approve", args: [target(), amount()] });
          break;
        case "pause":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "pause" });
          break;
        case "unpause":
          data = encodeFunctionData({ abi: tokenWriteAbi, functionName: "unpause" });
          break;
        case "grant":
        case "revoke": {
          const role = keccak256(stringToHex(actionForm.role));
          data = actionKind === "grant"
            ? encodeFunctionData({ abi: tokenWriteAbi, functionName: "grantRole", args: [role, target()] })
            : encodeFunctionData({ abi: tokenWriteAbi, functionName: "revokeRole", args: [role, target()] });
          break;
        }
      }

      const hash = await provider.request({
        method: "eth_sendTransaction",
        params: [{ from: getAddress(walletAddress), to: token.address, data }],
      });
      if (typeof hash !== "string" || !/^0x[a-fA-F0-9]{64}$/.test(hash)) {
        throw new Error("The wallet did not return a valid transaction hash.");
      }
      setActionResult({ state: "pending", hash, message: "Transaction submitted. Waiting for an on-chain receipt." });

      for (let attempt = 0; attempt < 90; attempt += 1) {
        await new Promise((resolve) => window.setTimeout(resolve, 2_000));
        const receipt = await provider.request({ method: "eth_getTransactionReceipt", params: [hash] }) as { status?: unknown } | null;
        if (!receipt) continue;
        const successful = receipt.status === "0x1" || receipt.status === 1;
        if (successful) {
          setActionResult({ state: "success", hash, message: "Transaction included successfully. Chain data is refreshing." });
          notify("Transaction receipt confirmed by the selected RPC");
          await loadDashboard(true);
        } else {
          setActionResult({ state: "error", hash, message: "The transaction receipt reports a revert. No successful operation was recorded." });
        }
        return;
      }
      setActionResult({ state: "pending", hash, message: "Still awaiting a receipt. Check the transaction in the chain explorer." });
    } catch (error) {
      setActionResult({ state: "error", message: errorText(error) });
    }
  }

  async function copyAddress(value: string) {
    try {
      await navigator.clipboard.writeText(value);
      notify("Address copied");
    } catch {
      notify("Clipboard access was denied by the browser.");
    }
  }

  const token = dashboard?.token;
  const tokenSymbol = token?.symbol ?? "TOKEN";
  const decimals = token?.decimals ?? 18;
  const supplyPercent = token && BigInt(token.maxSupply) > BigInt(0)
    ? Math.min(100, Number((BigInt(token.totalSupply) * BigInt(10_000)) / BigInt(token.maxSupply)) / 100)
    : null;
  const statusLabel = loading ? "Syncing" : dashboard?.status === "ready" ? "Live chain data" : dashboard?.status === "rpc-only" ? "RPC connected" : dashboard?.status === "chain-mismatch" ? "Chain mismatch" : dashboard?.status === "degraded" ? "Degraded" : "Setup required";

  function renderConfigNotice() {
    if (dashboard?.status === "ready") return null;
    const rpcName = network === "bsc-testnet" ? "BSC_TESTNET_RPC_URL" : "BSC_MAINNET_RPC_URL";
    const tokenName = network === "bsc-testnet" ? "BSC_TESTNET_TOKEN_ADDRESS" : "BSC_MAINNET_TOKEN_ADDRESS";
    const description = apiError ?? dashboard?.message ?? "Configure a server-side RPC and a verified token address to enable live metrics.";
    return (
      <div className={`config-notice ${dashboard?.status === "chain-mismatch" ? "notice-danger" : ""}`}>
        <div className="notice-symbol"><Icon name={dashboard?.status === "chain-mismatch" ? "alert" : "settings"} size={19} /></div>
        <div className="notice-copy">
          <strong>{dashboard?.status === "chain-mismatch" ? "RPC network does not match" : "Live contract data is not configured"}</strong>
          <p>{description}</p>
          <div className="config-chips"><code>{rpcName}</code><code>{tokenName}</code></div>
        </div>
        <a href="/NETWORKS.md" className="text-link" target="_blank" rel="noreferrer">Setup guide <Icon name="external" size={14} /></a>
      </div>
    );
  }

  function renderOverview() {
    const progress = supplyPercent ?? 0;
    const circumference = 2 * Math.PI * 43;
    const offset = circumference - (progress / 100) * circumference;
    return (
      <>
        {renderConfigNotice()}
        <section className="metrics-grid" aria-label="On-chain metrics">
          <MetricCard label="Total supply" value={token ? `${formatAmount(token.totalSupply, decimals)} ${tokenSymbol}` : "—"} detail={token ? "Current outstanding supply" : "Awaiting contract config"} icon="token" accent="accent-mint" />
          <MetricCard label="Maximum supply" value={token ? `${formatAmount(token.maxSupply, decimals)} ${tokenSymbol}` : "—"} detail={token ? "Immutable contract cap" : "No deployed cap to read"} icon="shield" accent="accent-violet" />
          <MetricCard label="Lifetime burned" value={token ? `${formatAmount(token.totalBurned, decimals)} ${tokenSymbol}` : "—"} detail={token ? "Cumulative on-chain counter" : "Source unavailable"} icon="burn" accent="accent-orange" />
          <MetricCard label="Treasury balance" value={dashboard?.treasury ? `${formatAmount(dashboard.treasury.tokenBalance, decimals)} ${tokenSymbol}` : "—"} detail={dashboard?.treasury ? "Held directly by Safe" : "Safe address not configured"} icon="treasury" accent="accent-blue" />
        </section>

        <section className="overview-grid">
          <article className="panel supply-panel">
            <div className="supply-content">
              <div className="eyebrow"><span className="eyebrow-pulse" />Supply control</div>
              <h2>{token?.name ?? "Token infrastructure"}</h2>
              <p className="panel-description">{token ? `Live supply accounting for ${token.symbol} on ${dashboard?.network.name}.` : "Configure a deployed contract to inspect issuance, maximum supply and burn activity."}</p>
              {token ? (
                <div className="supply-progress-wrap">
                  <div className="supply-progress-labels"><span>Cap utilization</span><strong>{supplyPercent?.toFixed(2)}%</strong></div>
                  <div className="progress-track"><span style={{ width: `${supplyPercent ?? 0}%` }} /></div>
                  <div className="supply-progress-foot"><span>{formatAmount(token.totalSupply, decimals)} {token.symbol} issued</span><span>{formatAmount(token.maxSupply, decimals)} cap</span></div>
                </div>
              ) : (
                <div className="supply-progress-wrap"><div className="supply-progress-labels"><span>Cap utilization</span><strong>Unavailable</strong></div><div className="progress-track progress-track-empty"><span /></div><div className="supply-progress-foot"><span>No chain values are fabricated</span></div></div>
              )}
              <div className="supply-card-footer">
                {token ? <button className="inline-address" onClick={() => void copyAddress(token.address)}><span className="address-indicator" />{shortAddress(token.address)}<Icon name="copy" size={13} /></button> : <span className="muted-label">BSC Testnet-first release</span>}
                {token ? <a className="text-link" href={`${dashboard?.network.explorerUrl}/address/${token.address}`} target="_blank" rel="noreferrer">View contract <Icon name="external" size={14} /></a> : <span className="muted-label">No contract deployed</span>}
              </div>
            </div>
            <div className="supply-ring-area">
              <div className="supply-ring">
                <svg viewBox="0 0 100 100" role="img" aria-label={supplyPercent === null ? "Supply cap unavailable" : `${supplyPercent.toFixed(2)} percent of cap used`}>
                  <circle className="ring-bg" cx="50" cy="50" r="43" />
                  <circle className="ring-progress" cx="50" cy="50" r="43" style={{ strokeDasharray: circumference, strokeDashoffset: token ? offset : circumference }} />
                </svg>
                <div className="ring-center"><strong>{supplyPercent === null ? "—" : `${supplyPercent.toFixed(1)}%`}</strong><span>OF CAP</span></div>
              </div>
              <div className="ring-caption">{token ? "On-chain ratio" : "Waiting for data"}</div>
            </div>
          </article>

          <article className="panel network-card">
            <PanelTitle eyebrow="Infrastructure" title="Network status" action={<span className={`status-tag ${dashboard?.status === "ready" ? "tag-live" : "tag-muted"}`}><span />{statusLabel}</span>} />
            <div className="network-main">
              <div className="network-emblem"><span className="emblem-core" /><span className="emblem-orbit orbit-one" /><span className="emblem-orbit orbit-two" /></div>
              <div><strong>{dashboard?.network.name ?? "BNB Smart Chain Testnet"}</strong><span>Chain ID {dashboard?.observedChainId ?? currentSummary?.chainId ?? 97}</span></div>
            </div>
            <div className="network-stats">
              <div><span>Latest block</span><strong>{dashboard?.blockNumber ? `#${Number(dashboard.blockNumber).toLocaleString("en-US")}` : "—"}</strong></div>
              <div><span>Token contract</span><strong>{token ? shortAddress(token.address) : "Not configured"}</strong></div>
            </div>
            <div className="network-bottom"><span><span className={`small-status-dot ${dashboard?.status === "ready" || dashboard?.status === "rpc-only" ? "is-green" : ""}`} />{dashboard?.network.nativeCurrency ?? "tBNB"} · RPC state</span><button onClick={() => void loadDashboard()} aria-label="Refresh on-chain data" className="icon-button"><Icon name="refresh" size={15} /></button></div>
          </article>
        </section>

        <section className="panel activity-panel">
          <PanelTitle
            eyebrow="On-chain event stream"
            title="Recent token transfers"
            action={<button className="button-secondary button-compact" onClick={() => setActiveSection("activity")}>View activity <Icon name="arrow" size={14} /></button>}
          />
          {dashboard?.history.status === "available" && dashboard.history.items.length > 0 ? (
            <TransferTable items={dashboard.history.items.slice(0, 5)} decimals={decimals} symbol={tokenSymbol} explorerUrl={dashboard.network.explorerUrl} />
          ) : (
            <EmptyState icon="activity" title={dashboard?.history.status === "available" ? "No transfers in this window" : "Transfer history unavailable"} detail={dashboard?.history.message ?? "Transfer events will appear after a contract is configured and the RPC is reachable."} />
          )}
        </section>
        <div className="data-footnote"><Icon name="shield" size={14} />Live values are read from the selected chain. Historical activity is limited to a recent RPC block window.</div>
      </>
    );
  }

  function renderToken() {
    return (
      <>
        {renderConfigNotice()}
        <div className="token-page-grid">
          <section className="panel token-controls">
            <PanelTitle eyebrow="Contract interactions" title="Token operations" action={<span className="status-tag tag-muted"><Icon name="wallet" size={13} /> Wallet-signed</span>} />
            <p className="panel-description">Transactions are sent from your connected wallet directly to the contract. Role checks and the supply cap are enforced on-chain.</p>
            {!walletAddress ? <div className="inline-warning"><Icon name="wallet" size={16} />Connect a wallet to prepare transactions.</div> : !connectedToSelected ? <div className="inline-warning warning-danger"><Icon name="alert" size={16} />Connected wallet is on a different chain.<button onClick={() => void switchWalletNetwork()}>Switch network</button></div> : mainnetLocked ? <div className="inline-warning warning-danger"><Icon name="shield" size={16} />Mainnet writes are locked by server policy.</div> : null}
            <div className="operation-grid">
              <button className="operation-tile" onClick={() => openAction("transfer")} disabled={!canSign}>
                <span className="operation-icon operation-mint"><Icon name="send" /></span><span><strong>Transfer</strong><small>Send tokens to an address</small></span><Icon name="arrow" size={15} />
              </button>
              <button className="operation-tile" onClick={() => openAction("approve")} disabled={!canSign}>
                <span className="operation-icon operation-blue"><Icon name="access" /></span><span><strong>Approve</strong><small>Set a spender allowance</small></span><Icon name="arrow" size={15} />
              </button>
              <button className="operation-tile" onClick={() => openAction("mint")} disabled={!canSign || !walletRoles?.isMinter}>
                <span className="operation-icon operation-violet"><Icon name="mint" /></span><span><strong>Mint tokens</strong><small>{walletRoles?.isMinter ? "Minter role verified on-chain" : "Requires MINTER_ROLE"}</small></span><Icon name="arrow" size={15} />
              </button>
              <button className="operation-tile" onClick={() => openAction("burn")} disabled={!canSign}>
                <span className="operation-icon operation-orange"><Icon name="burn" /></span><span><strong>Burn own tokens</strong><small>Burn from connected balance</small></span><Icon name="arrow" size={15} />
              </button>
              <button className="operation-tile operation-wide" onClick={() => openAction(token?.paused ? "unpause" : "pause")} disabled={!canSign || !walletRoles?.isPauser}>
                <span className={`operation-icon ${token?.paused ? "operation-mint" : "operation-slate"}`}><Icon name={token?.paused ? "play" : "pause"} /></span><span><strong>{token?.paused ? "Unpause transfers" : "Emergency pause"}</strong><small>{walletRoles?.isPauser ? "PAUSER_ROLE verified on-chain" : "Requires PAUSER_ROLE"}</small></span><span className={`pause-state ${token?.paused ? "paused" : ""}`}><i />{token?.paused ? "Paused" : "Active"}</span>
              </button>
            </div>
            {!canSign && !mainnetLocked && dashboard?.token ? <p className="operation-footnote">Connect an account on the selected network. Contract permissions are checked again by the chain.</p> : null}
          </section>

          <section className="panel token-account-panel">
            <PanelTitle eyebrow="Supply controls" title="Supply accounting" />
            <div className="account-balance-card">
              <span className="account-label">Connected account balance</span>
              <strong>{token?.wallet ? `${formatAmount(token.wallet.balance, decimals)} ${token.symbol}` : "—"}</strong>
              <span>{walletAddress ? shortAddress(walletAddress) : "Connect a wallet to read balance"}</span>
            </div>
            <div className="account-rows">
              <div><span>Current supply</span><strong>{token ? `${formatAmount(token.totalSupply, decimals)} ${token.symbol}` : "—"}</strong></div>
              <div><span>Lifetime minted</span><strong>{token ? `${formatAmount(token.totalMinted, decimals)} ${token.symbol}` : "—"}</strong></div>
              <div><span>Cumulative burned</span><strong>{token ? `${formatAmount(token.totalBurned, decimals)} ${token.symbol}` : "—"}</strong></div>
              <div><span>Maximum supply</span><strong>{token ? `${formatAmount(token.maxSupply, decimals)} ${token.symbol}` : "—"}</strong></div>
              <div><span>Circulating supply</span><strong className="value-muted">Not defined</strong></div>
            </div>
            {token ? <a className="button-secondary account-explorer" href={`${dashboard?.network.explorerUrl}/token/${token.address}`} target="_blank" rel="noreferrer">Open token on explorer <Icon name="external" size={14} /></a> : null}
          </section>
        </div>
        <div className="information-banner"><Icon name="alert" size={17} /><p><strong>Token policy:</strong> the maximum supply is immutable. No market value, redemption right or circulating-supply definition is configured. Always verify the recipient and network in your wallet before signing.</p></div>
      </>
    );
  }

  function renderTreasury() {
    const safe = dashboard?.treasury;
    return (
      <>
        <section className="treasury-hero panel">
          <div className="treasury-hero-copy">
            <div className="eyebrow">Non-custodial custody</div>
            <h2>Assets stay in the Safe.</h2>
            <p>This dashboard reads treasury balances from the selected chain. It does not custody assets, collect signatures or provide a withdrawal bypass.</p>
          </div>
          <div className="treasury-orbit"><div><Icon name="treasury" size={28} /></div><span className="orbit-ring orbit-ring-a" /><span className="orbit-ring orbit-ring-b" /></div>
        </section>
        {safe ? (
          <>
            <section className="metrics-grid treasury-metrics">
              <MetricCard label="Token balance" value={`${formatAmount(safe.tokenBalance, decimals)} ${tokenSymbol}`} detail="Read from token.balanceOf(Safe)" icon="token" accent="accent-mint" />
              <MetricCard label="Native balance" value={`${formatAmount(safe.nativeBalance, 18)} ${dashboard?.network.nativeCurrency ?? "BNB"}`} detail="Read from chain account state" icon="treasury" accent="accent-blue" />
              <MetricCard label="Treasury address" value={shortAddress(safe.address)} detail="Configured Safe account" icon="multisig" accent="accent-violet" />
              <MetricCard label="Valuation" value="Not configured" detail="No price oracle or NAV policy" icon="activity" accent="accent-orange" />
            </section>
            <section className="panel safe-address-panel">
              <PanelTitle eyebrow="On-chain custody address" title="Safe treasury" action={<span className="status-tag tag-live"><span />Chain read</span>} />
              <div className="safe-address-line"><code>{safe.address}</code><button className="icon-button" onClick={() => void copyAddress(safe.address)} aria-label="Copy treasury address"><Icon name="copy" size={16} /></button><a className="table-link" href={`${dashboard?.network.explorerUrl}/address/${safe.address}`} target="_blank" rel="noreferrer" aria-label="View treasury on explorer"><Icon name="external" size={16} /></a></div>
              <p className="panel-description">Safe owners, threshold and pending requests are controlled by the Safe deployment. This dashboard does not infer or fabricate signer configuration.</p>
              <a className="button-primary safe-open" href="https://app.safe.global/" target="_blank" rel="noreferrer">Open Safe interface <Icon name="external" size={15} /></a>
            </section>
          </>
        ) : (
          <section className="panel"><EmptyState icon="treasury" title="Treasury Safe is not configured" detail="Set a verified Safe address for the selected network. Until then no treasury balance is shown." /></section>
        )}
        <div className="information-banner"><Icon name="shield" size={17} /><p>Do not fund a Safe address until the deployed Safe version, owners, threshold and recovery process have been independently verified on this exact network.</p></div>
      </>
    );
  }

  function renderActivity() {
    const history = dashboard?.history;
    return (
      <section className="panel activity-panel full-activity-panel">
        <PanelTitle eyebrow="On-chain event stream" title="Token transfer activity" action={<button className="button-secondary button-compact" onClick={() => void loadDashboard()}><Icon name="refresh" size={14} /> Refresh</button>} />
        <div className="history-summary"><span><span className={`small-status-dot ${history?.status === "available" ? "is-green" : ""}`} />{history?.status === "available" ? "RPC event query available" : "History unavailable"}</span><span>Window: {history?.lookbackBlocks ?? "2,000"} blocks</span><span>Chain: {dashboard?.network.name ?? "—"}</span></div>
        {history?.status === "available" && history.items.length > 0 ? <TransferTable items={history.items} decimals={decimals} symbol={tokenSymbol} explorerUrl={dashboard?.network.explorerUrl ?? "https://testnet.bscscan.com"} /> : <EmptyState icon="activity" title={history?.status === "available" ? "No transfers found in this window" : "No indexed data available"} detail={history?.message ?? "Configure the chain RPC and token address to request recent transfer logs."} />}
        <p className="history-disclaimer">This is a bounded log query, not a complete transaction index or accounting ledger. For historical completeness, use the block explorer or a reorg-aware indexer.</p>
      </section>
    );
  }

  function renderMultisig() {
    const safe = dashboard?.treasury;
    return (
      <>
        <section className="multisig-hero panel">
          <div className="multisig-badge"><Icon name="multisig" size={25} /></div>
          <div><div className="eyebrow">External threshold authority</div><h2>Safe manages approvals.</h2><p>The treasury is the Safe smart account itself. This control plane deliberately does not implement a custom multisignature algorithm.</p></div>
        </section>
        <section className="multisig-grid">
          <article className="panel multisig-card">
            <PanelTitle eyebrow="Treasury account" title="Safe connection" />
            {safe ? <><div className="safe-address-line"><code>{shortAddress(safe.address, 10, 8)}</code><button className="icon-button" onClick={() => void copyAddress(safe.address)} aria-label="Copy Safe address"><Icon name="copy" size={15} /></button></div><div className="account-rows compact-rows"><div><span>Selected network</span><strong>{dashboard?.network.name}</strong></div><div><span>Native balance</span><strong>{formatAmount(safe.nativeBalance, 18)} {dashboard?.network.nativeCurrency}</strong></div><div><span>Threshold status</span><strong className="value-muted">Read in Safe interface</strong></div></div></> : <EmptyState icon="multisig" title="No treasury address configured" detail="Pending requests cannot be fetched without a verified Safe address." />}
            <a className="button-primary safe-open" href="https://app.safe.global/" target="_blank" rel="noreferrer">Open Safe{safe ? " and review transactions" : " interface"} <Icon name="external" size={15} /></a>
          </article>
          <article className="panel pending-panel">
            <PanelTitle eyebrow="Request queue" title="Pending operations" action={<span className="status-tag tag-muted">Not indexed</span>} />
            <EmptyState icon="multisig" title="Safe Transaction Service not connected" detail="Pending Safe proposals are not queried by this release. Use the official Safe interface for proposals, confirmations, cancellations and execution status." />
            <div className="pending-foot"><span>On-chain threshold enforcement remains active</span><Icon name="shield" size={15} /></div>
          </article>
        </section>
        <div className="information-banner"><Icon name="alert" size={17} /><p>Verify Safe contract version and deployment support on {dashboard?.network.name ?? "the selected network"} before any deposit. Interface availability alone is not proof of a valid Safe.</p></div>
      </>
    );
  }

  function renderAccess() {
    const rows = [
      { role: "DEFAULT_ADMIN_ROLE", detail: "Manage roles; delayed two-step administrator transfer", active: walletRoles?.isDefaultAdmin ?? false },
      { role: "MINTER_ROLE", detail: "Issue tokens up to the immutable supply cap", active: walletRoles?.isMinter ?? false },
      { role: "PAUSER_ROLE", detail: "Pause or resume token updates", active: walletRoles?.isPauser ?? false },
    ] as const;
    return (
      <>
        {renderConfigNotice()}
        <section className="panel access-panel">
          <PanelTitle eyebrow="Least privilege · contract enforced" title="Role assignments" action={walletAddress ? <span className="status-tag tag-muted">Viewing {shortAddress(walletAddress)}</span> : null} />
          {!walletAddress ? <div className="inline-warning"><Icon name="wallet" size={16} />Connect a wallet to read its on-chain roles.</div> : null}
          <div className="role-table">
            {rows.map((row) => (
              <div className="role-row" key={row.role}>
                <div className="role-icon"><Icon name={row.role === "DEFAULT_ADMIN_ROLE" ? "shield" : row.role === "MINTER_ROLE" ? "mint" : "pause"} size={17} /></div>
                <div className="role-info"><strong>{roleLabels[row.role]}</strong><span><code>{row.role}</code> · {row.detail}</span></div>
                <div className="role-status"><span className={`role-indicator ${row.active ? "role-active" : ""}`} />{walletAddress ? row.active ? "Granted" : "Not granted" : "Connect wallet"}</div>
              </div>
            ))}
          </div>
          <div className="role-actions">
            <div><strong>Role administration</strong><span>Default-admin Safe must sign grant or revoke calls. The contract remains the final authority.</span></div>
            <div className="role-action-buttons">
              <button className="button-secondary" onClick={() => openAction("grant")} disabled={!canSign || !walletRoles?.isDefaultAdmin}><Icon name="mint" size={15} />Grant role</button>
              <button className="button-secondary button-danger" onClick={() => openAction("revoke")} disabled={!canSign || !walletRoles?.isDefaultAdmin}><Icon name="close" size={15} />Revoke role</button>
            </div>
          </div>
        </section>
        <div className="information-banner"><Icon name="shield" size={17} /><p>No `BURNER_ROLE`, `OPERATOR_ROLE` or `AUDITOR_ROLE` is created. Holders burn their own tokens; read-only auditors require no privileged role.</p></div>
      </>
    );
  }

  function renderNetworks() {
    const summaries = networkSummaries.length ? networkSummaries : dashboard ? [dashboard.network] : [];
    return (
      <>
        <section className="network-page-intro panel"><div><div className="eyebrow">Multi-chain roadmap</div><h2>BSC first. TRON is a separate phase.</h2><p>Network adapters never silently substitute a chain or reuse an EVM deployment on TVM.</p></div><div className="roadmap-pills"><span className="roadmap-live"><i />BSC supported</span><span className="roadmap-future">TRON planned</span></div></section>
        <div className="network-config-grid">
          {summaries.map((item) => {
            const selected = item.key === network;
            const rpcKey = item.key === "bsc-testnet" ? "BSC_TESTNET_RPC_URL" : "BSC_MAINNET_RPC_URL";
            const tokenKey = item.key === "bsc-testnet" ? "BSC_TESTNET_TOKEN_ADDRESS" : "BSC_MAINNET_TOKEN_ADDRESS";
            const treasuryKey = item.key === "bsc-testnet" ? "BSC_TESTNET_TREASURY_ADDRESS" : "BSC_MAINNET_TREASURY_ADDRESS";
            return (
              <article className={`panel network-config-card ${selected ? "network-selected" : ""}`} key={item.key}>
                <div className="network-card-header"><div className="network-emblem small-emblem"><span className="emblem-core" /><span className="emblem-orbit orbit-one" /></div><div><span className="eyebrow">{item.key === "bsc-testnet" ? "Engineering environment" : "Production network"}</span><h3>{item.name}</h3></div>{selected ? <span className="selected-chip">Selected</span> : <button className="button-secondary button-compact" onClick={() => setNetwork(item.key)}>Select network</button>}</div>
                <div className="network-details"><div><span>Chain ID</span><strong>{item.chainId}</strong></div><div><span>Native token</span><strong>{item.nativeCurrency}</strong></div><div><span>RPC endpoint</span><strong className={item.configured.rpc ? "text-green" : "value-muted"}>{item.configured.rpc ? "Configured · server only" : "Not configured"}</strong></div><div><span>Token address</span><strong className={item.configured.token ? "text-green" : "value-muted"}>{item.configured.token ? "Configured" : "Not configured"}</strong></div><div><span>Treasury Safe</span><strong className={item.configured.treasury ? "text-green" : "value-muted"}>{item.configured.treasury ? "Configured" : "Not configured"}</strong></div><div><span>Wallet writes</span><strong className={item.writesEnabled ? "text-green" : "value-muted"}>{item.writesEnabled ? "Allowed by app policy" : "Locked by default"}</strong></div></div>
                <div className="env-list"><span>Server environment</span><code>{rpcKey}</code><code>{tokenKey}</code><code>{treasuryKey}</code></div>
                <a className="text-link" href={item.explorerUrl} target="_blank" rel="noreferrer">Open explorer <Icon name="external" size={14} /></a>
              </article>
            );
          })}
        </div>
        <section className="panel tron-roadmap"><div className="tron-icon"><Icon name="network" size={20} /></div><div><div className="eyebrow">Future network adapter</div><h3>TRON · TRC-20</h3><p>Not enabled. Requires a dedicated contract, TVM/compiler review, TronLink connection, TRON RPC, explorer verification and testnet evidence.</p></div><span className="roadmap-future">Planned</span></section>
        <div className="information-banner"><Icon name="alert" size={17} /><p>Mainnet deployment and real-asset operations are not authorized by this dashboard. Verify all network details against official documentation before release.</p></div>
      </>
    );
  }

  let content: ReactNode;
  switch (activeSection) {
    case "token": content = renderToken(); break;
    case "treasury": content = renderTreasury(); break;
    case "activity": content = renderActivity(); break;
    case "multisig": content = renderMultisig(); break;
    case "access": content = renderAccess(); break;
    case "networks": content = renderNetworks(); break;
    default: content = renderOverview();
  }

  const groupedSections = ["Workspace", "Control plane"];
  const actionTitle: Record<ActionKind, string> = {
    transfer: "Transfer tokens",
    mint: "Mint tokens",
    burn: "Burn own tokens",
    approve: "Approve spender",
    pause: "Pause token updates",
    unpause: "Resume token updates",
    grant: "Grant contract role",
    revoke: "Revoke contract role",
  };

  return (
    <div className="app-shell" data-theme={theme}>
      {sidebarOpen ? <button className="sidebar-backdrop" aria-label="Close navigation" onClick={() => setSidebarOpen(false)} /> : null}
      <aside className={`sidebar ${sidebarOpen ? "sidebar-open" : ""}`}>
        <div className="brand-lockup">
          <div className="brand-symbol"><span /><span /><span /><span /></div>
          <div><strong>ATLAS</strong><span>ASSET INFRASTRUCTURE</span></div>
          <button className="sidebar-close icon-button" onClick={() => setSidebarOpen(false)} aria-label="Close navigation"><Icon name="close" size={17} /></button>
        </div>
        <div className="environment-card"><div className="environment-indicator"><span /><span /></div><div><strong>{network === "bsc-testnet" ? "Testnet mode" : "Mainnet view"}</strong><span>{network === "bsc-testnet" ? "BNB Smart Chain" : "Production network"}</span></div><Icon name="chevron" size={14} /></div>
        <nav className="side-nav" aria-label="Main navigation">
          {groupedSections.map((group) => (
            <div className="nav-group" key={group}>
              <div className="nav-group-label">{group}</div>
              {sections.filter((item) => item.group === group).map((item) => (
                <button className={`nav-item ${activeSection === item.id ? "nav-active" : ""}`} key={item.id} onClick={() => { setActiveSection(item.id); setSidebarOpen(false); }}>
                  <Icon name={item.icon} size={17} /><span>{item.label}</span>{item.id === "networks" ? <span className="nav-count">2</span> : null}
                </button>
              ))}
            </div>
          ))}
        </nav>
        <div className="sidebar-bottom">
          <div className="sidebar-security"><div className="security-icon"><Icon name="shield" size={16} /></div><div><strong>Non-custodial by design</strong><span>Keys stay in your wallet</span></div></div>
          <a className="sidebar-doc-link" href="https://docs.openzeppelin.com/contracts/5.x/" target="_blank" rel="noreferrer"><span>Security references</span><Icon name="external" size={13} /></a>
          <div className="sidebar-version"><span>ATLAS CONTROL PLANE</span><span>v0.1 · BSC</span></div>
        </div>
      </aside>

      <div className="main-stage">
        <header className="topbar">
          <div className="topbar-left">
            <button className="mobile-menu icon-button" aria-label="Open navigation" onClick={() => setSidebarOpen(true)}><Icon name="menu" size={19} /></button>
            <div className="breadcrumb"><span>Operations</span><i>/</i><strong>{pageTitle}</strong></div>
          </div>
          <div className="topbar-actions">
            <div className="network-picker-wrap">
              <span className={`network-picker-dot ${dashboard?.status === "ready" ? "online" : ""}`} />
              <select aria-label="Select blockchain network" value={network} onChange={(event) => setNetwork(event.target.value as NetworkKey)}>
                <option value="bsc-testnet">BSC Testnet</option>
                <option value="bsc-mainnet">BSC Mainnet</option>
              </select>
              <Icon name="chevron" size={14} />
            </div>
            <button className="icon-button theme-toggle" aria-label={`Switch to ${theme === "dark" ? "light" : "dark"} theme`} onClick={toggleTheme}><Icon name={theme === "dark" ? "sun" : "moon"} size={17} /></button>
            <div className="wallet-control">
              {walletAddress ? (
                <button className="wallet-connected" onClick={() => setWalletMenuOpen((open) => !open)}><span className="wallet-online-dot" /><span className="wallet-short">{shortAddress(walletAddress)}</span><Icon name="chevron" size={13} /></button>
              ) : (
                <button className="button-primary connect-button" onClick={() => setWalletMenuOpen((open) => !open)} disabled={connecting}><Icon name="wallet" size={16} />{connecting ? "Connecting…" : "Connect wallet"}</button>
              )}
              {walletMenuOpen ? (
                <div className="wallet-dropdown">
                  {walletAddress ? <><div className="wallet-dropdown-address"><span>Connected account</span><code>{walletAddress}</code></div><button onClick={() => void copyAddress(walletAddress)}><Icon name="copy" size={15} />Copy address</button><button onClick={() => disconnectWallet()} className="dropdown-danger"><Icon name="close" size={15} />Disconnect</button></> : <><span className="dropdown-title">Choose a wallet</span><button onClick={() => void connectWallet()} disabled={connecting}><Icon name="wallet" size={15} />Browser wallet <small>MetaMask · Trust Wallet</small></button><span className="wallet-provider-note">WalletConnect-compatible providers work when injected by your wallet environment.</span></>}
                </div>
              ) : null}
            </div>
          </div>
        </header>

        <main className="page-content">
          <div className="page-heading">
            <div><div className="page-kicker"><span className="live-kicker-dot" />DIGITAL ASSET OPERATIONS</div><h1>{activeSection === "overview" ? "Portfolio overview" : pageTitle}</h1><p>{activeSection === "overview" ? "On-chain visibility for your token, treasury and operational controls." : activeSection === "networks" ? "Manage environment visibility and network readiness." : `Review ${pageTitle.toLowerCase()} state directly from the selected chain.`}</p></div>
            <div className="page-heading-right"><span className={`status-tag ${dashboard?.status === "ready" ? "tag-live" : "tag-muted"}`}><span />{statusLabel}</span><button className="button-secondary button-compact" onClick={() => void loadDashboard()} disabled={loading}><Icon name="refresh" size={14} />{loading ? "Syncing" : "Refresh"}</button></div>
          </div>
          {apiError ? <div className="api-error-banner"><Icon name="alert" size={16} /><span>{apiError}</span><button onClick={() => void loadDashboard()}>Retry</button></div> : null}
          {content}
          <footer className="page-footer"><span>Atlas control plane <i>·</i> Chain remains the source of truth</span><span>{dashboard?.blockNumber ? `Last read at block #${Number(dashboard.blockNumber).toLocaleString("en-US")}` : "Awaiting configured chain data"}</span></footer>
        </main>
      </div>

      {actionKind ? (
        <div className="modal-backdrop" role="presentation" onMouseDown={(event) => { if (event.target === event.currentTarget) closeAction(); }}>
          <section className="action-modal" role="dialog" aria-modal="true" aria-labelledby="action-title">
            <div className="modal-header"><div className="modal-icon"><Icon name={actionKind === "burn" ? "burn" : actionKind === "pause" ? "pause" : actionKind === "unpause" ? "play" : actionKind === "mint" ? "mint" : actionKind === "grant" || actionKind === "revoke" ? "access" : "send"} size={20} /></div><button className="icon-button" onClick={closeAction} aria-label="Close transaction dialog"><Icon name="close" size={17} /></button></div>
            <div className="eyebrow">Wallet-confirmed transaction</div><h2 id="action-title">{actionTitle[actionKind]}</h2><p className="modal-description">Review the details in your wallet. The contract enforces roles, allowances, pause state and supply limits.</p>
            {actionKind !== "pause" && actionKind !== "unpause" ? (
              <form onSubmit={submitAction}>
                {(actionKind === "transfer" || actionKind === "mint" || actionKind === "approve" || actionKind === "grant" || actionKind === "revoke") ? (
                  <label className="form-field"><span>{actionKind === "approve" ? "Spender address" : actionKind === "grant" || actionKind === "revoke" ? "Role member address" : "Recipient address"}</span><input autoFocus placeholder="0x…" value={actionForm.target} onChange={(event) => setActionForm((form) => ({ ...form, target: event.target.value }))} autoComplete="off" spellCheck={false} /></label>
                ) : null}
                {(actionKind === "transfer" || actionKind === "mint" || actionKind === "burn" || actionKind === "approve") ? (
                  <label className="form-field"><span>Amount <small>{tokenSymbol}</small></span><input inputMode="decimal" placeholder="0.00" value={actionForm.amount} onChange={(event) => setActionForm((form) => ({ ...form, amount: event.target.value }))} autoComplete="off" /><span className="field-help">Display units · {decimals} decimals. No fiat conversion is applied.</span></label>
                ) : null}
                {(actionKind === "grant" || actionKind === "revoke") ? (
                  <label className="form-field"><span>Role</span><select value={actionForm.role} onChange={(event) => setActionForm((form) => ({ ...form, role: event.target.value }))}><option value="MINTER_ROLE">MINTER_ROLE · Issue tokens</option><option value="PAUSER_ROLE">PAUSER_ROLE · Pause token</option></select><span className="field-help">Default administrator transfer is delayed and cannot be granted through this form.</span></label>
                ) : null}
                {actionResult.message ? <ActionMessage result={actionResult} explorerUrl={dashboard?.network.explorerUrl ?? "https://testnet.bscscan.com"} /> : null}
                {walletAddress && !connectedToSelected ? <button type="button" className="button-secondary switch-modal-button" onClick={() => void switchWalletNetwork()}>Switch wallet to {dashboard?.network.name ?? "selected network"}</button> : null}
                <div className="modal-footer"><button type="button" className="button-secondary" onClick={closeAction} disabled={actionResult.state === "submitting"}>Cancel</button><button type="submit" className="button-primary" disabled={actionResult.state === "submitting" || actionResult.state === "pending" || actionResult.state === "success"}><Icon name="shield" size={15} />{actionResult.state === "submitting" ? "Waiting for wallet…" : actionResult.state === "pending" ? "Transaction pending" : actionResult.state === "success" ? "Confirmed" : "Review & sign"}</button></div>
              </form>
            ) : (
              <form onSubmit={submitAction}>
                <div className="pause-confirmation"><Icon name="alert" size={18} /><span>{actionKind === "pause" ? "Pausing blocks transfers, mint and burn until an authorized unpause." : "Resuming re-enables token updates. Confirm the incident review before proceeding."}</span></div>
                {actionResult.message ? <ActionMessage result={actionResult} explorerUrl={dashboard?.network.explorerUrl ?? "https://testnet.bscscan.com"} /> : null}
                <div className="modal-footer"><button type="button" className="button-secondary" onClick={closeAction} disabled={actionResult.state === "submitting"}>Cancel</button><button type="submit" className="button-primary" disabled={actionResult.state === "submitting" || actionResult.state === "pending" || actionResult.state === "success"}><Icon name="shield" size={15} />{actionResult.state === "submitting" ? "Waiting for wallet…" : actionResult.state === "pending" ? "Transaction pending" : actionResult.state === "success" ? "Confirmed" : "Review & sign"}</button></div>
              </form>
            )}
            <div className="modal-safety"><span className="small-status-dot is-green" />Private keys remain in your wallet · Never share a seed phrase</div>
          </section>
        </div>
      ) : null}

      {toast ? <div className="toast-message" role="status"><Icon name="check" size={16} /><span>{toast}</span><button onClick={() => setToast(null)} aria-label="Dismiss notification"><Icon name="close" size={14} /></button></div> : null}
    </div>
  );
}

function ActionMessage({ result, explorerUrl }: { result: ActionResult; explorerUrl: string }) {
  return (
    <div className={`action-result result-${result.state}`} role="status">
      <Icon name={result.state === "success" ? "check" : result.state === "error" ? "alert" : "activity"} size={16} />
      <div><span>{result.message}</span>{result.hash ? <a href={`${explorerUrl}/tx/${result.hash}`} target="_blank" rel="noreferrer">View transaction <Icon name="external" size={12} /></a> : null}</div>
    </div>
  );
}
