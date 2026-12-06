import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import type { Snapshot } from "./rules";

export interface MonitorState {
  lastBlock?: bigint;
  lastPoolReserveAsset?: bigint;
  snapshot?: Snapshot;
  sentKeys: string[];
  consecutiveFailures: number;
}

const MAX_KEYS = 1000;

/** JSON cannot hold bigint, so bigints are stored as strings tagged with a trailing "n". */
function replacer(_key: string, value: unknown): unknown {
  return typeof value === "bigint" ? `${value.toString()}n` : value;
}

function reviver(_key: string, value: unknown): unknown {
  return typeof value === "string" && /^-?\d+n$/.test(value) ? BigInt(value.slice(0, -1)) : value;
}

export function loadState(path: string): MonitorState {
  if (!existsSync(path)) return { sentKeys: [], consecutiveFailures: 0 };
  const parsed = JSON.parse(readFileSync(path, "utf8"), reviver) as Partial<MonitorState>;
  return { sentKeys: [], consecutiveFailures: 0, ...parsed };
}

/** Writes atomically (temp file, then rename) so a crash never leaves a half-written file. */
export function saveState(path: string, state: MonitorState): void {
  mkdirSync(dirname(path), { recursive: true });
  const trimmed = { ...state, sentKeys: state.sentKeys.slice(-MAX_KEYS) };
  const temp = `${path}.tmp`;
  writeFileSync(temp, JSON.stringify(trimmed, replacer, 2));
  renameSync(temp, path);
}
