#!/usr/bin/env bash
# Full deployment rehearsal on a throwaway local chain that mimics BSC Testnet.
#
# Starts its own anvil node with chain ID 97, installs the official Safe v1.4.1 bytecode
# (test/fixtures/safe-v1.4.1) at the canonical addresses, then runs the real deployment scripts
# with the defaults in config/bsc-testnet.json: four Safes (treasury, admin, minter, pauser), the
# token, and VerifyContracts.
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

# anvil development account 0 (deployer) and accounts 1-3 (Safe owners). Public test keys.
DEPLOYER_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
DEPLOYER_ADDRESS="0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
REHEARSAL_OWNERS="0x70997970C51812dc3A010C7d01b50e0d17dc79C8,0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC,0x90F79bf6EB2c4f870365E96eaB2b6F5d4aB2F7aD"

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

install_code() {
  local name="$1" address="$2" code
  code="$(node -p "require('./test/fixtures/safe-v1.4.1/${name}.json').deployedBytecode")"
  cast rpc --rpc-url "$RPC" anvil_setCode "$address" "$code" >/dev/null
}
install_code SafeL2 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762
install_code SafeProxyFactory 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67
install_code CompatibilityFallbackHandler 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99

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

for label in treasury admin minter pauser; do
  echo "==> Safe: ${label}"
  SAFE_LABEL="$label" run_script "Safe deployed" script/DeployTreasury.s.sol \
    --private-key "$DEPLOYER_KEY" --broadcast
done

echo "==> Token"
run_script "Token deployed" script/DeployToken.s.sol --private-key "$DEPLOYER_KEY" --broadcast

echo "==> Verification"
DEPLOYER_ADDRESS="$DEPLOYER_ADDRESS" run_script "^  " script/VerifyContracts.s.sol

echo "Rehearsal manifests: ${OUT_DIR}/97/"
