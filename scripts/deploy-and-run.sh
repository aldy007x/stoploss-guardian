#!/usr/bin/env bash
# StopLoss Guardian — LIVE testnet deployment + full-loop run.
#
# Run this AFTER the throwaway wallet (project/.keys/wallet.txt) holds
# >= 0.12 Sepolia ETH. It will:
#   1. swap 0.05 Sepolia ETH -> ~5 lREACT via the Reactive faucet contract
#   2. deploy PriceOracle (Sepolia), StopLossReactive (Lasna), GuardedVault (Sepolia)
#   3. wire the vault into the RSC, fund fee reserves on both sides
#   4. open a 0.01 ETH position, publish $2,500 (must NOT fire),
#      then $1,500 (MUST fire) and wait for the callback to close the position
#   5. write every address + tx hash to deployments/live-run.md
#
# Everything is testnet. The only key used is the throwaway project key.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"

SEPOLIA_RPC="${SEPOLIA_RPC:-https://ethereum-sepolia-rpc.publicnode.com}"
LASNA_RPC="${LASNA_RPC:-https://lasna-rpc.rnk.dev/}"
SYSTEM=0x8888888888888888888888888888888888888888
SEPOLIA_PROXY=0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4
FAUCET=0x9b9BB25f1A81078C544C829c5EB7822d747Cf434

ADDR=$(cut -f1 .keys/wallet.txt)
PK=$(cut -f2 .keys/wallet.txt)
mkdir -p deployments
LOG=deployments/live-run.log
exec > >(tee -a "$LOG") 2>&1

echo "=== StopLoss Guardian live run — $(date -u +%FT%TZ) ==="
echo "Deployer (throwaway): $ADDR"

retry() { # retry N cmd...
  local n=$1; shift
  local i
  for i in $(seq 1 "$n"); do
    if "$@"; then return 0; fi
    echo "  (attempt $i failed, retrying...)"; sleep 5
  done
  return 1
}

deploy() { # deploy RPC ARTIFACT_JSON CTOR_SIG [ARGS...] ; echoes "addr txhash"
  local rpc=$1 art=$2 sig=$3; shift 3
  local bc
  bc=$(python3 -c "import json,sys; print(json.load(open('$art'))['bytecode']['object'])")
  if [ "$sig" != "none" ]; then
    local enc
    enc=$(cast abi-encode "$sig" "$@")
    bc="${bc}${enc#0x}"
  fi
  local out
  out=$(cast send --rpc-url "$rpc" --private-key "$PK" --json ${DEPLOY_VALUE:+--value "$DEPLOY_VALUE"} --create "$bc")
  echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['status']=='0x1', d; print(d['contractAddress'], d['transactionHash'])"
}

send() { # send RPC TO SIG [ARGS...]  (uses $SEND_VALUE if set)
  local rpc=$1 to=$2 sig=$3; shift 3
  cast send "$to" "$sig" "$@" --rpc-url "$rpc" --private-key "$PK" --json ${SEND_VALUE:+--value "$SEND_VALUE"} \
    | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['status']=='0x1', d; print(d['transactionHash'])"
}

# --- 0. Balance gate ---------------------------------------------------------
BAL=$(cast balance "$ADDR" --rpc-url "$SEPOLIA_RPC")
echo "Sepolia ETH balance: $BAL wei"
if [ "$(python3 -c "print(1 if $BAL >= 120000000000000000 else 0)")" != "1" ]; then
  echo "ABORT: need >= 0.12 Sepolia ETH at $ADDR before running."
  echo "Get it from https://sepolia-faucet.pk910.de (captcha + PoW mining, human step)"
  echo "or any Sepolia faucet, then re-run this script."
  exit 1
fi

# --- 1. Sepolia ETH -> lREACT ------------------------------------------------
if ! SEND_VALUE=0.05ether send "$SEPOLIA_RPC" "$FAUCET" "request(address)" "$ADDR"; then
  echo "request() failed; falling back to a plain transfer to the faucet contract"
  cast send "$FAUCET" --value 0.05ether --rpc-url "$SEPOLIA_RPC" --private-key "$PK" --json \
    | python3 -c "import json,sys; print('faucet transfer tx:', json.load(sys.stdin)['transactionHash'])"
fi
for i in $(seq 1 20); do
  LREACT=$(retry 3 cast balance "$ADDR" --rpc-url "$LASNA_RPC" || echo 0)
  echo "lREACT balance: $LREACT wei"
  [ "$(python3 -c "print(1 if $LREACT >= 4000000000000000000 else 0)")" = "1" ] && break
  sleep 15
done

# --- 2. Deploy ----------------------------------------------------------------
read -r ORACLE ORACLE_TX <<< "$(deploy "$SEPOLIA_RPC" out/PriceOracle.sol/PriceOracle.json none)"
echo "PriceOracle (Sepolia):        $ORACLE  deploy tx $ORACLE_TX"
TX=$(send "$SEPOLIA_RPC" "$ORACLE" "setPrice(int256)" 300000000000)
echo "Initial price \$3,000:         tx $TX"

read -r RSC RSC_TX <<< "$(DEPLOY_VALUE=1ether deploy "$LASNA_RPC" out/StopLossReactive.sol/StopLossReactive.json "constructor(address,int256)" "$ORACLE" 200000000000)"
echo "StopLossReactive (Lasna):     $RSC  deploy tx $RSC_TX"

read -r VAULT VAULT_TX <<< "$(deploy "$SEPOLIA_RPC" out/GuardedVault.sol/GuardedVault.json "constructor(address,address)" "$SEPOLIA_PROXY" "$RSC")"
echo "GuardedVault (Sepolia):       $VAULT  deploy tx $VAULT_TX"

TX=$(send "$LASNA_RPC" "$RSC" "setVault(address)" "$VAULT")
echo "setVault:                     tx $TX"

# --- 3. Fund fee reserves ------------------------------------------------------
TX=$(SEND_VALUE=2ether send "$LASNA_RPC" "$SYSTEM" "depositTo(address)" "$RSC")
echo "RSC reserves (2 lREACT):      tx $TX"
TX=$(SEND_VALUE=0.05ether send "$SEPOLIA_RPC" "$SEPOLIA_PROXY" "depositTo(address)" "$VAULT")
echo "Vault reserves (0.05 ETH):    tx $TX"

# --- 4. Open position + benign update ------------------------------------------
TX=$(SEND_VALUE=0.01ether send "$SEPOLIA_RPC" "$VAULT" "deposit()")
echo "Position opened (0.01 ETH):   tx $TX"

TX=$(send "$SEPOLIA_RPC" "$ORACLE" "setPrice(int256)" 250000000000)
echo "Benign update \$2,500:         tx $TX"
echo "Waiting for the network to deliver the benign reaction (no fire expected)..."
for i in $(seq 1 20); do
  sleep 15
  REACTIONS=$(retry 3 cast call "$RSC" "reactions()(uint256)" --rpc-url "$LASNA_RPC" | awk '{print $1}') || REACTIONS=0
  TRIGGERED=$(retry 3 cast call "$RSC" "triggered()(bool)" --rpc-url "$LASNA_RPC") || TRIGGERED=unknown
  echo "  reactions=$REACTIONS triggered=$TRIGGERED"
  [ "$REACTIONS" != "0" ] && break
done
[ "$TRIGGERED" = "true" ] && { echo "ERROR: fired above threshold!"; exit 1; }

# --- 5. The crash ---------------------------------------------------------------
CRASH_TX=$(send "$SEPOLIA_RPC" "$ORACLE" "setPrice(int256)" 150000000000)
echo "CRASH update \$1,500:          tx $CRASH_TX"
echo "Waiting for the callback to close the position (up to ~15 min)..."
CLOSED=""
for i in $(seq 1 45); do
  sleep 20
  OPEN=$(cast call "$VAULT" "positionOpen()(bool)" --rpc-url "$SEPOLIA_RPC") || OPEN=unknown
  echo "  positionOpen=$OPEN"
  if [ "$OPEN" = "false" ]; then CLOSED=1; break; fi
done
[ -n "$CLOSED" ] || { echo "ERROR: position still open after timeout — check Reactscan for the RSC status/debt."; exit 1; }

# --- 6. Collect the loop's tx hashes (best effort) -------------------------------
REACTIVE_TX=$(cast logs --rpc-url "$LASNA_RPC" --address "$RSC" --json "StopLossTriggered(int256,uint256,uint256)" 2>/dev/null \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(d[-1]['transactionHash'] if d else 'NOT-FOUND')" || echo NOT-FOUND)
CALLBACK_TX=$(cast logs --rpc-url "$SEPOLIA_RPC" --address "$VAULT" --json "StopLossExecuted(address,uint256,int256,uint256)" 2>/dev/null \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(d[-1]['transactionHash'] if d else 'NOT-FOUND')" || echo NOT-FOUND)

cat > deployments/live-run.md <<EOF
# Live run — StopLoss Guardian (testnets)

## Contract addresses
- PriceOracle (Ethereum Sepolia): $ORACLE
- StopLossReactive (Reactive Lasna): $RSC
- GuardedVault (Ethereum Sepolia): $VAULT

## Full-loop transaction hashes
- Origin event — price crash \$3,000 -> \$1,500 (Sepolia): $CRASH_TX
- Reactive transaction (Lasna): $REACTIVE_TX
- Callback — position closed (Sepolia): $CALLBACK_TX

## Supporting transactions
- Oracle deploy: $ORACLE_TX | RSC deploy: $RSC_TX | Vault deploy: $VAULT_TX

## Explorers
- https://sepolia.etherscan.io/address/$ORACLE
- https://lasna.reactscan.net/address/$RSC
- https://sepolia.etherscan.io/address/$VAULT
EOF
echo "=== DONE. Summary written to deployments/live-run.md ==="
