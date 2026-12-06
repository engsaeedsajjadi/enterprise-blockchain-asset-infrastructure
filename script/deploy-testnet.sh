#!/usr/bin/env bash
# One-command BSC Testnet deployment, run on the operator's own computer.
#
#   1. Creates (once) six password-encrypted Foundry keystores in ~/.foundry/keystores:
#      dat-testnet-deployer and dat-testnet-owner-1..5. Keys never leave this computer.
#   2. If config/bsc-testnet.json has no Safe owners yet, writes the five owner addresses there.
#   3. Waits until the deployer holds enough test BNB (fund it from the official faucet).
#   4. Deploys the 3-of-5 treasury Safe, then the token, PancakeSwap pool, 12-month liquidity
#      lock and locked reserve, skipping anything already recorded in deployments/97/.
#   5. Runs VerifyContracts and, when ETHERSCAN_API_KEY is set, verifies sources on BscScan.
#
# TESTNET ONLY. Holding all five owner keys on one computer is acceptable for a testnet trial
# and nothing more: mainnet owners must be separate people with hardware wallets.
#
# Usage:  script/deploy-testnet.sh
# Options (environment):
#   BSC_TESTNET_RPC_URL     default https://bsc-testnet-rpc.publicnode.com
#   ETHERSCAN_API_KEY       optional; enables BscScan source verification
#   MIN_DEPLOYER_BALANCE    default 0.05 (tBNB)
#   GAS_PRICE_WEI           default 1000000000 (1 gwei, legacy transactions)
#   KEYSTORE_DIR            default ~/.foundry/keystores
#   KEYSTORE_PASSWORD_FILE  optional; otherwise the password is asked once

set -euo pipefail
cd "$(dirname "$0")/.."

RPC="${BSC_TESTNET_RPC_URL:-https://bsc-testnet-rpc.publicnode.com}"
KEYSTORE_DIR="${KEYSTORE_DIR:-$HOME/.foundry/keystores}"
MIN_BALANCE="${MIN_DEPLOYER_BALANCE:-0.05}"
CONFIG="config/bsc-testnet.json"
MANIFESTS="${DEPLOYMENTS_DIR:-deployments}/97"
FAUCET_URL="https://www.bnbchain.org/en/testnet-faucet"
EXPLORER="https://testnet.bscscan.com"
FORGE_ARGS="${FORGE_ARGS:-}"

DEPLOYER="dat-testnet-deployer"
OWNERS=(dat-testnet-owner-1 dat-testnet-owner-2 dat-testnet-owner-3 dat-testnet-owner-4 dat-testnet-owner-5)

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

for tool in forge cast node; do
  command -v "$tool" >/dev/null || die "missing $tool (install Foundry: https://getfoundry.sh, and Node.js)"
done
[ -d node_modules/@openzeppelin ] || die "run 'npm ci' first"

say "Checking network"
CHAIN_ID="$(cast chain-id --rpc-url "$RPC")" || die "cannot reach $RPC"
[ "$CHAIN_ID" = "97" ] || die "RPC is chain $CHAIN_ID, expected BSC Testnet (97). Refusing to continue."
echo "BSC Testnet reachable at $RPC"

# ---------------------------------------------------------------- password
PASSWORD_FILE="$(mktemp)"
chmod 600 "$PASSWORD_FILE"
trap 'rm -f "$PASSWORD_FILE"' EXIT
if [ -n "${KEYSTORE_PASSWORD_FILE:-}" ]; then
  cat "$KEYSTORE_PASSWORD_FILE" > "$PASSWORD_FILE"
else
  echo "Typing is hidden: nothing appears on screen while you type. Press Enter when done."
  read -r -s -p "Keystore password (new or existing, at least 8 characters): " PASSWORD \
    || die "no password was entered"
  echo
  [ ${#PASSWORD} -ge 8 ] || die "the password must be at least 8 characters (got ${#PASSWORD})"
  printf '%s' "$PASSWORD" > "$PASSWORD_FILE"
  unset PASSWORD
fi

# ---------------------------------------------------------------- wallets
mkdir -p "$KEYSTORE_DIR"
ensure_wallet() {
  local name="$1"
  if [ ! -f "$KEYSTORE_DIR/$name" ]; then
    cast wallet new "$KEYSTORE_DIR" "$name" --unsafe-password "$(cat "$PASSWORD_FILE")" >/dev/null
    echo "created keystore $KEYSTORE_DIR/$name" >&2
  fi
  cast wallet address --keystore "$KEYSTORE_DIR/$name" --password-file "$PASSWORD_FILE"
}

say "Wallets"
DEPLOYER_ADDRESS="$(ensure_wallet "$DEPLOYER")"
OWNER_ADDRESSES=()
for name in "${OWNERS[@]}"; do OWNER_ADDRESSES+=("$(ensure_wallet "$name")"); done
echo "deployer: $DEPLOYER_ADDRESS"
for i in "${!OWNERS[@]}"; do echo "owner $((i + 1)):  ${OWNER_ADDRESSES[$i]}"; done

CONFIGURED_OWNERS="$(node -p "require('./$CONFIG').safes.owners.length")"
if [ "$CONFIGURED_OWNERS" = "0" ]; then
  OWNERS_JSON="$(printf '"%s",' "${OWNER_ADDRESSES[@]}")"
  node -e "
    const fs = require('fs');
    const c = JSON.parse(fs.readFileSync('$CONFIG', 'utf8'));
    c.safes.owners = [${OWNERS_JSON%,}];
    fs.writeFileSync('$CONFIG', JSON.stringify(c, null, 2) + '\n');
  "
  echo "wrote the five owner addresses to $CONFIG"
else
  echo "$CONFIG already lists $CONFIGURED_OWNERS owner(s); using those"
fi

# ---------------------------------------------------------------- funding
say "Deployer balance"
balance() { cast balance "$DEPLOYER_ADDRESS" --rpc-url "$RPC" --ether; }
enough() { node -e "process.exit(Number(process.argv[1]) >= Number(process.argv[2]) ? 0 : 1)" "$(balance)" "$MIN_BALANCE"; }
if ! enough; then
  echo "The deployer needs at least $MIN_BALANCE tBNB. Current: $(balance)"
  echo "Get test BNB for this address from $FAUCET_URL :"
  echo
  echo "    $DEPLOYER_ADDRESS"
  echo
  echo "Waiting for funds (checking every 15 s, Ctrl+C to stop)..."
  until enough; do sleep 15; done
fi
echo "balance: $(balance) tBNB"

# ---------------------------------------------------------------- deployment
SIGNER=(--keystore "$KEYSTORE_DIR/$DEPLOYER" --password-file "$PASSWORD_FILE" --sender "$DEPLOYER_ADDRESS")
# BSC has no EIP-1559 base fee, so Foundry's automatic estimate can come out at 1 wei and the
# transaction never confirms. Send legacy transactions at a fixed price instead (default 1 gwei).
GAS=(--legacy --with-gas-price "${GAS_PRICE_WEI:-1000000000}")
run() {
  # shellcheck disable=SC2086
  forge script "$@" --rpc-url "$RPC" "${SIGNER[@]}" "${GAS[@]}" $FORGE_ARGS
}

# Foundry writes a manifest while preparing a broadcast, before the transactions confirm. If a
# transaction was dropped, the manifest points at an address with no code: discard it and redo.
discard_if_not_deployed() {
  local file="$1" field="$2" address
  [ -f "$file" ] || return 0
  address="$(node -p "require('./$file').$field")"
  if [ "$(cast code "$address" --rpc-url "$RPC")" = "0x" ]; then
    echo "Recorded address $address has no code on chain (transaction never confirmed); redeploying."
    rm -f "$file"
  fi
}
discard_if_not_deployed "$MANIFESTS/safe-treasury.json" address
discard_if_not_deployed "$MANIFESTS/system.json" token

if [ -f "$MANIFESTS/safe-treasury.json" ]; then
  say "Treasury Safe already deployed; skipping"
else
  say "Deploying the treasury Safe"
  SAFE_LABEL=treasury run script/DeployTreasury.s.sol --broadcast | grep -E "Safe deployed|Threshold|Error" || true
  [ -f "$MANIFESTS/safe-treasury.json" ] || die "treasury Safe was not recorded; see the output above"
fi

if [ -f "$MANIFESTS/system.json" ]; then
  say "Token, pool and locks already deployed; skipping"
else
  RESERVE_ASSET="$(node -p "require('./$CONFIG').reserveAsset")"
  if [ -n "$RESERVE_ASSET" ]; then
    NEEDED="$(node -p "const c=require('./$CONFIG'); c.reserve.depositUnits + c.liquidity.reserveAssetAmountUnits")"
    HAVE="$(cast call "$RESERVE_ASSET" 'balanceOf(address)(uint256)' "$DEPLOYER_ADDRESS" --rpc-url "$RPC" | cut -d' ' -f1)"
    node -e "process.exit(BigInt(process.argv[1]) >= BigInt(process.argv[2]) * 10n**18n ? 0 : 1)" "$HAVE" "$NEEDED" \
      || die "the deployer needs at least $NEEDED units of $RESERVE_ASSET for the pool and the reserve"
  fi
  say "Deploying token, PancakeSwap pool, liquidity lock and reserve"
  run script/DeploySystem.s.sol --broadcast | grep -E "^  [A-Z]|Error" || true
  [ -f "$MANIFESTS/system.json" ] || die "system was not recorded; see the output above"
fi

field() { node -p "require('./$MANIFESTS/system.json').$1"; }
TOKEN_ADDRESS="$(field token)"

say "Verifying on-chain configuration"
forge script script/VerifyContracts.s.sol --rpc-url "$RPC" $FORGE_ARGS | sed -n '/== Logs ==/,/^$/p'

if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  say "Verifying sources on BscScan"
  verify() {
    # Constructor arguments are read back from each contract's creation transaction.
    # shellcheck disable=SC2086
    forge verify-contract "$1" "$2" --chain 97 --etherscan-api-key "$ETHERSCAN_API_KEY" \
      --rpc-url "$RPC" --guess-constructor-args --watch $FORGE_ARGS || echo "verification of $1 needs a retry"
  }
  verify "$TOKEN_ADDRESS" contracts/token/FixedSupplyToken.sol:FixedSupplyToken
  verify "$(field liquidityLock)" contracts/locks/LiquidityLock.sol:LiquidityLock
  verify "$(field reserveVault)" contracts/locks/ReserveVault.sol:ReserveVault
  if [ "$(field testReserveAsset)" = "true" ]; then
    verify "$(field reserveAsset)" contracts/token/FixedSupplyToken.sol:FixedSupplyToken
  fi
else
  say "BscScan source verification skipped (set ETHERSCAN_API_KEY to enable)"
fi

say "Done"
echo "Token:          $EXPLORER/address/$TOKEN_ADDRESS"
echo "Treasury Safe:  $EXPLORER/address/$(node -p "require('./$MANIFESTS/safe-treasury.json').address")"
echo "Pool (LP):      $EXPLORER/address/$(field pair)"
echo "Liquidity lock: $EXPLORER/address/$(field liquidityLock)"
echo "Reserve vault:  $EXPLORER/address/$(field reserveVault)"
echo "Reserve asset:  $EXPLORER/address/$(field reserveAsset)"
echo
echo "Commit $MANIFESTS/, broadcast/*/97/ and $CONFIG as the deployment record."
echo "Keystores stay in $KEYSTORE_DIR; back them up and keep the password safe."
