#!/usr/bin/env bash
# One-command BSC Testnet deployment, run on the operator's own computer.
#
#   1. Creates (once) four password-encrypted Foundry keystores in ~/.foundry/keystores:
#      dat-testnet-deployer and dat-testnet-owner-1..3. Keys never leave this computer.
#   2. If config/bsc-testnet.json has no Safe owners yet, writes the three owner addresses there.
#   3. Waits until the deployer holds enough test BNB (fund it from the official faucet).
#   4. Deploys the four Safes and the token, skipping anything already in deployments/97/.
#   5. Runs VerifyContracts and, when ETHERSCAN_API_KEY is set, verifies the token on BscScan.
#
# TESTNET ONLY. Holding all three owner keys on one computer is acceptable for a testnet trial
# and nothing more: mainnet owners must be separate people with hardware wallets.
#
# Usage:  script/deploy-testnet.sh
# Options (environment):
#   BSC_TESTNET_RPC_URL     default https://bsc-testnet-rpc.publicnode.com
#   ETHERSCAN_API_KEY       optional; enables BscScan source verification
#   MIN_DEPLOYER_BALANCE    default 0.02 (tBNB)
#   KEYSTORE_DIR            default ~/.foundry/keystores
#   KEYSTORE_PASSWORD_FILE  optional; otherwise the password is asked once

set -euo pipefail
cd "$(dirname "$0")/.."

RPC="${BSC_TESTNET_RPC_URL:-https://bsc-testnet-rpc.publicnode.com}"
KEYSTORE_DIR="${KEYSTORE_DIR:-$HOME/.foundry/keystores}"
MIN_BALANCE="${MIN_DEPLOYER_BALANCE:-0.02}"
CONFIG="config/bsc-testnet.json"
MANIFESTS="${DEPLOYMENTS_DIR:-deployments}/97"
FAUCET_URL="https://www.bnbchain.org/en/testnet-faucet"
EXPLORER="https://testnet.bscscan.com"
FORGE_ARGS="${FORGE_ARGS:-}"

DEPLOYER="dat-testnet-deployer"
OWNERS=(dat-testnet-owner-1 dat-testnet-owner-2 dat-testnet-owner-3)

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
  read -r -s -p "Keystore password (new or existing): " PASSWORD; echo
  [ ${#PASSWORD} -ge 8 ] || die "use at least 8 characters"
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
  echo "wrote the three owner addresses to $CONFIG"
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
run() {
  # shellcheck disable=SC2086
  forge script "$@" --rpc-url "$RPC" "${SIGNER[@]}" $FORGE_ARGS
}

for label in treasury admin minter pauser; do
  if [ -f "$MANIFESTS/safe-$label.json" ]; then
    say "Safe '$label' already deployed; skipping"
    continue
  fi
  say "Deploying Safe '$label'"
  SAFE_LABEL="$label" run script/DeployTreasury.s.sol --broadcast | grep -E "Safe deployed|Error" || true
  [ -f "$MANIFESTS/safe-$label.json" ] || die "Safe '$label' was not recorded; see the output above"
done

if [ -f "$MANIFESTS/token.json" ]; then
  say "Token already deployed; skipping"
else
  say "Deploying token"
  run script/DeployToken.s.sol --broadcast | grep -E "Token deployed|Error" || true
  [ -f "$MANIFESTS/token.json" ] || die "token was not recorded; see the output above"
fi

TOKEN_ADDRESS="$(node -p "require('./$MANIFESTS/token.json').address")"

say "Verifying on-chain configuration"
DEPLOYER_ADDRESS="$DEPLOYER_ADDRESS" forge script script/VerifyContracts.s.sol --rpc-url "$RPC" $FORGE_ARGS \
  | sed -n '/== Logs ==/,/^$/p'

if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  say "Verifying source on BscScan"
  # One constructor argument per line, passed to cast as separate arguments (no shell eval).
  mapfile -t CTOR_ARGS < <(node -e "
    const t = require('./$MANIFESTS/token.json');
    [t.name, t.symbol, String(t.initialSupply), String(t.maxSupply), t.initialRecipient,
      t.adminSafe, t.minterSafe, t.pauserSafe].forEach(v => console.log(v));
  ")
  CTOR="$(cast abi-encode 'constructor(string,string,uint256,uint256,address,address,address,address)' "${CTOR_ARGS[@]}")"
  # shellcheck disable=SC2086
  forge verify-contract "$TOKEN_ADDRESS" contracts/token/DigitalAssetToken.sol:DigitalAssetToken \
    --chain 97 --etherscan-api-key "$ETHERSCAN_API_KEY" --constructor-args "$CTOR" --watch $FORGE_ARGS
else
  say "BscScan source verification skipped (set ETHERSCAN_API_KEY to enable)"
fi

say "Done"
echo "Token:    $EXPLORER/address/$TOKEN_ADDRESS"
for label in treasury admin minter pauser; do
  echo "Safe $label: $EXPLORER/address/$(node -p "require('./$MANIFESTS/safe-$label.json').address")"
done
echo
echo "Commit $MANIFESTS/, broadcast/*/97/ and $CONFIG as the deployment record."
echo "Keystores stay in $KEYSTORE_DIR; back them up and keep the password safe."
