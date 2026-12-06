#!/usr/bin/env bash
# Full deployment rehearsal on a throwaway local chain that mimics BSC Testnet.
#
# Starts its own anvil node with chain ID 97 and installs, at the official testnet addresses:
#   - Safe v1.4.1 (test/fixtures/safe-v1.4.1), and
#   - a Uniswap-V2 AMM (test/fixtures/uniswap-v2; the code PancakeSwap V2 forked) as PancakeSwap.
# It then runs the real deployment scripts with config/bsc-testnet.json: the 3-of-5 treasury
# Safe, DeploySystem (token, pool, liquidity lock, reserve vault) and VerifyContracts.
#
# It never talks to a real network. Signing uses anvil's well-known development accounts, whose
# keys are public and only meaningful on this local node. Output goes to deployments/.rehearsal/
# (git-ignored) so it cannot be mistaken for a real testnet record.
#
# Usage: script/rehearse-local.sh            (needs forge, cast, anvil and node on PATH)
#        FORGE_ARGS="--use /path/to/solc" script/rehearse-local.sh

set -euo pipefail

cd "$(dirname "$0")/.."

PORT="${REHEARSAL_PORT:-8546}"
RPC="http://127.0.0.1:${PORT}"
OUT_DIR="deployments/.rehearsal"
FORGE_ARGS="${FORGE_ARGS:-}"

PANCAKE_FACTORY="0x6725F303b657a9451d8BA641348b6761A6CC7a17"
PANCAKE_ROUTER="0xD99D1c33F9fC3444f8101754aBC46c52416550D1"

# anvil development account 0 (deployer) and accounts 1-5 (Safe owners). Public test keys.
DEPLOYER_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
DEPLOYER_ADDRESS="0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
REHEARSAL_OWNERS="0x70997970C51812dc3A010C7d01b50e0d17dc79C8,0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC,0x90F79bf6EB2c4f870365E96eaB2b6F5d4aB2F7aD,0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65,0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc"

for tool in forge cast anvil node; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done

if cast chain-id --rpc-url "$RPC" >/dev/null 2>&1; then
  echo "Port ${PORT} is already in use. Set REHEARSAL_PORT to a free port." >&2
  exit 1
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

anvil --chain-id 97 --port "$PORT" --silent &
ANVIL_PID=$!
trap 'kill "$ANVIL_PID" 2>/dev/null || true' EXIT

for _ in $(seq 1 50); do
  cast chain-id --rpc-url "$RPC" >/dev/null 2>&1 && break
  sleep 0.2
done
[ "$(cast chain-id --rpc-url "$RPC")" = "97" ] || { echo "Local node did not start." >&2; exit 1; }

fixture() { node -p "require('./test/fixtures/$1.json').$2"; }

set_code() { cast rpc --rpc-url "$RPC" anvil_setCode "$1" "$2" >/dev/null; }

# Deploys creation code (plus encoded constructor args) and prints the new address.
create() {
  cast send --rpc-url "$RPC" --private-key "$DEPLOYER_KEY" --json --create "$1" \
    | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>console.log(JSON.parse(s).contractAddress))"
}

echo "==> Installing Safe v1.4.1 and the V2 AMM at the official testnet addresses"
set_code 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762 "$(fixture safe-v1.4.1/SafeL2 deployedBytecode)"
set_code 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67 "$(fixture safe-v1.4.1/SafeProxyFactory deployedBytecode)"
set_code 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99 "$(fixture safe-v1.4.1/CompatibilityFallbackHandler deployedBytecode)"

FACTORY_ARGS="$(cast abi-encode 'constructor(address)' "$DEPLOYER_ADDRESS")"
FACTORY="$(create "$(fixture uniswap-v2/UniswapV2Factory bytecode)${FACTORY_ARGS#0x}")"
set_code "$PANCAKE_FACTORY" "$(cast code "$FACTORY" --rpc-url "$RPC")"
WETH="$(create "$(fixture uniswap-v2/WETH9 bytecode)")"
ROUTER_ARGS="$(cast abi-encode 'constructor(address,address)' "$PANCAKE_FACTORY" "$WETH")"
ROUTER="$(create "$(fixture uniswap-v2/UniswapV2Router02 bytecode)${ROUTER_ARGS#0x}")"
set_code "$PANCAKE_ROUTER" "$(cast code "$ROUTER" --rpc-url "$RPC")"

export DEPLOYMENTS_DIR="$OUT_DIR"
export FOUNDRY_BROADCAST="$OUT_DIR/broadcast"
export SAFE_OWNERS="$REHEARSAL_OWNERS"

run_script() {
  # Runs one forge script; on failure prints its output and stops the rehearsal.
  local pattern="$1" output
  shift
  # shellcheck disable=SC2086
  if ! output="$(forge script "$@" --rpc-url "$RPC" $FORGE_ARGS 2>&1)"; then
    echo "$output" | tail -n 25 >&2
    echo "Rehearsal failed." >&2
    exit 1
  fi
  echo "$output" | grep -E "$pattern" || true
}

echo "==> Treasury Safe (threshold from config)"
SAFE_LABEL=treasury run_script "Safe deployed|Threshold" script/DeployTreasury.s.sol \
  --private-key "$DEPLOYER_KEY" --broadcast

echo "==> Token, pool, liquidity lock and reserve"
run_script "^  [A-Z]" script/DeploySystem.s.sol --private-key "$DEPLOYER_KEY" \
  --sender "$DEPLOYER_ADDRESS" --broadcast

echo "==> Verification"
run_script "^  " script/VerifyContracts.s.sol

if [ "${REHEARSE_MONITOR:-1}" = "1" ]; then
  echo "==> Monitor: alerts for a treasury outflow and a large sell"
  TELEGRAM_LOG="$OUT_DIR/telegram.log"
  TELEGRAM_PORT="${REHEARSAL_TELEGRAM_PORT:-8765}"
  # Stand-in for the Telegram Bot API that records each message body.
  node -e "
    const fs = require('fs');
    require('http').createServer((req, res) => {
      let body = '';
      req.on('data', (c) => (body += c)).on('end', () => {
        fs.appendFileSync('$TELEGRAM_LOG', body + '\n');
        res.setHeader('content-type', 'application/json');
        res.end('{\"ok\":true}');
      });
    }).listen($TELEGRAM_PORT, '127.0.0.1');
  " &
  TELEGRAM_PID=$!
  trap 'kill "$ANVIL_PID" "$TELEGRAM_PID" 2>/dev/null || true' EXIT
  sleep 0.5

  run_monitor() {
    RPC_URL="$RPC" CONFIRMATIONS=1 STATE_FILE="$OUT_DIR/monitor-state.json" \
      TELEGRAM_BOT_TOKEN=rehearsal TELEGRAM_CHAT_ID=1 \
      TELEGRAM_API_BASE="http://127.0.0.1:$TELEGRAM_PORT" \
      npx tsx monitor/src/index.ts --once
  }
  run_monitor >/dev/null

  TOKEN="$(node -p "require('./$OUT_DIR/97/system.json').token")"
  USD="$(node -p "require('./$OUT_DIR/97/system.json').reserveAsset")"
  TREASURY="$(node -p "require('./$OUT_DIR/97/safe-treasury.json').address")"
  AMOUNT="20000000000000000000000000" # 20,000,000 tokens

  # Local-only shortcut: impersonate the treasury Safe instead of collecting signatures.
  cast rpc --rpc-url "$RPC" anvil_impersonateAccount "$TREASURY" >/dev/null
  cast rpc --rpc-url "$RPC" anvil_setBalance "$TREASURY" 0xDE0B6B3A7640000 >/dev/null
  cast send --rpc-url "$RPC" --unlocked --from "$TREASURY" "$TOKEN" \
    'transfer(address,uint256)' "$DEPLOYER_ADDRESS" "$AMOUNT" >/dev/null
  cast send --rpc-url "$RPC" --private-key "$DEPLOYER_KEY" "$TOKEN" \
    'approve(address,uint256)' "$PANCAKE_ROUTER" "$AMOUNT" >/dev/null
  cast send --rpc-url "$RPC" --private-key "$DEPLOYER_KEY" "$PANCAKE_ROUTER" \
    'swapExactTokensForTokens(uint256,uint256,address[],address,uint256)' \
    "$AMOUNT" 1 "[$TOKEN,$USD]" "$DEPLOYER_ADDRESS" 99999999999 >/dev/null
  cast rpc --rpc-url "$RPC" anvil_mine 2 >/dev/null

  run_monitor >/dev/null
  for expected in "Daily status" "Tokens left the treasury" "Large sell into the pool"; do
    if grep -q "$expected" "$TELEGRAM_LOG"; then
      echo "  alert delivered: $expected"
    else
      echo "Missing alert: $expected" >&2
      cat "$TELEGRAM_LOG" >&2
      exit 1
    fi
  done
fi

echo "Rehearsal manifests: ${OUT_DIR}/97/"

if [ "${KEEP_NODE:-0}" = "1" ]; then
  trap - EXIT
  [ -n "${TELEGRAM_PID:-}" ] && kill "$TELEGRAM_PID" 2>/dev/null || true
  echo "Local chain left running at $RPC (pid $ANVIL_PID). View it in the dashboard with:"
  echo "  BSC_TESTNET_RPC_URL=$RPC DEPLOYMENTS_DIR=$OUT_DIR npm run dev"
fi
