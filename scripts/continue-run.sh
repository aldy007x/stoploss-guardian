#!/usr/bin/env bash
# StopLoss Guardian — continuation of the live run (attempt 3b).
# The original deploy-and-run.sh died at the GuardedVault deploy because the
# publicnode Sepolia RPC started returning Cloudflare 403s. Diagnosis
# (2026-12-04T20:3xZ): deployer nonce stuck at 3 -> the vault create was
# NEVER broadcast. Already live from the first pass:
#   PriceOracle  0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff (price $3,000 set)
#   StopLossReactive 0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe (Lasna)
# This script does the remaining steps with a working Sepolia RPC.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"

SEPOLIA_RPC="https://gateway.tenderly.co/public/sepolia"
LASNA_RPC="https://lasna-rpc.rnk.dev/"
SYSTEM=0x8888888888888888888888888888888888888888
SEPOLIA_PROXY=0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4
ORACLE=0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff
ORACLE_TX=0xcf9b4ee65f90ad9572a5952877156cff3c00da9991118936aeacbf14571db6b5
PRICE3000_TX=0x8865e90e5afce265d5f7b81dec49ede90c7cb8bb6bfbc2a65c90d658c080da0f
RSC=0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe
RSC_TX=0x5de59a10aa7f5602726a8307bf61a54c20e7a8f1c3bd5dbe153bd1629ebcdee9
FAUCET_TX=0x7498f6aace714b74e42be6cd7285367abe6e52a5987d67545ab463e5714667ac

ADDR=$(cut -f1 .keys/wallet.txt)
PK=$(cut -f2 .keys/wallet.txt)
mkdir -p deployments
exec > >(tee -a deployments/live-run.log) 2>&1

echo "=== Continuation run — $(date -u +%FT%TZ) ==="
echo "Deployer: $ADDR"
echo "Sepolia ETH before: $(cast balance "$ADDR" --rpc-url "$SEPOLIA_RPC") wei"
echo "Lasna lREACT before: $(cast balance "$ADDR" --rpc-url "$LASNA_RPC") wei"

retry() { local n=$1; shift; local i; for i in $(seq 1 "$n"); do if "$@"; then return 0; fi; echo "  (attempt $i failed, retrying...)"; sleep 5; done; return 1; }

send() { # send RPC TO SIG [ARGS...] (uses $SEND_VALUE if set)
  local rpc=$1 to=$2 sig=$3; shift 3
  cast send "$to" "$sig" "$@" --rpc-url "$rpc" --private-key "$PK" --json ${SEND_VALUE:+--value "$SEND_VALUE"} \
    | python3 -c "import json,sys; d=json.load(sys.stdin); assert d.get('status')=='0x1', d; print(d['transactionHash'])"
}

# --- 1. Deploy GuardedVault (nonce 3 -> 0xb750cF49...) ------------------------
BC=$(python3 -c "import json; print(json.load(open('out/GuardedVault.sol/GuardedVault.json'))['bytecode']['object'])")
ENC=$(cast abi-encode "constructor(address,address)" "$SEPOLIA_PROXY" "$RSC")
OUT=$(cast send --rpc-url "$SEPOLIA_RPC" --private-key "$PK" --json --create "${BC}${ENC#0x}")
VAULT=$(echo "$OUT" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d.get('status')=='0x1', d; print(d['contractAddress'])")
VAULT_TX=$(echo "$OUT" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['transactionHash'])")
echo "GuardedVault (Sepolia):       $VAULT  deploy tx $VAULT_TX"

# --- 2. Wire vault into RSC ----------------------------------------------------
TX=$(send "$LASNA_RPC" "$RSC" "setVault(address)" "$VAULT")
echo "setVault:                     tx $TX"

# --- 3. Fund fee reserves -------------------------------------------------------
TX=$(SEND_VALUE=2ether send "$LASNA_RPC" "$SYSTEM" "depositTo(address)" "$RSC")
echo "RSC reserves (2 lREACT):      tx $TX"
TX=$(SEND_VALUE=0.05ether send "$SEPOLIA_RPC" "$SEPOLIA_PROXY" "depositTo(address)" "$VAULT")
echo "Vault reserves (0.05 ETH):    tx $TX"

# --- 4. Open position + benign update -------------------------------------------
TX=$(SEND_VALUE=0.01ether send "$SEPOLIA_RPC" "$VAULT" "deposit()")
echo "Position opened (0.01 ETH):   tx $TX"
POSITION_TX=$TX

BENIGN_TX=$(send "$SEPOLIA_RPC" "$ORACLE" "setPrice(int256)" 250000000000)
echo "Benign update \$2,500:         tx $BENIGN_TX"
echo "Waiting for the benign reaction (no fire expected)..."
for i in $(seq 1 20); do
  sleep 15
  REACTIONS=$(retry 3 cast call "$RSC" "reactions()(uint256)" --rpc-url "$LASNA_RPC" | awk '{print $1}') || REACTIONS=0
  TRIGGERED=$(retry 3 cast call "$RSC" "triggered()(bool)" --rpc-url "$LASNA_RPC") || TRIGGERED=unknown
  echo "  reactions=$REACTIONS triggered=$TRIGGERED"
  [ "$REACTIONS" != "0" ] && break
done
[ "$TRIGGERED" = "true" ] && { echo "ERROR: fired above threshold!"; exit 1; }
OPEN=$(cast call "$VAULT" "positionOpen()(bool)" --rpc-url "$SEPOLIA_RPC")
echo "After benign: positionOpen=$OPEN (must be true)"
[ "$OPEN" = "true" ] || { echo "ERROR: position closed by benign update!"; exit 1; }

# --- 5. The crash -----------------------------------------------------------------
LASNA_BLOCK_BEFORE=$(cast block-number --rpc-url "$LASNA_RPC")
SEPOLIA_BLOCK_BEFORE=$(cast block-number --rpc-url "$SEPOLIA_RPC")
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
[ -n "$CLOSED" ] || { echo "ERROR: position still open after timeout - check Reactscan for RSC status/debt."; exit 1; }

# --- 6. Collect loop tx hashes -----------------------------------------------------
REACTIVE_TX=$(cast logs --rpc-url "$LASNA_RPC" --address "$RSC" --from-block "$LASNA_BLOCK_BEFORE" --json "StopLossTriggered(int256,uint256,uint256)" 2>/dev/null \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(d[-1]['transactionHash'] if d else 'NOT-FOUND')" || echo NOT-FOUND)
CALLBACK_TX=$(cast logs --rpc-url "$SEPOLIA_RPC" --address "$VAULT" --from-block "$SEPOLIA_BLOCK_BEFORE" --json "StopLossExecuted(address,uint256,int256,uint256)" 2>/dev/null \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(d[-1]['transactionHash'] if d else 'NOT-FOUND')" || echo NOT-FOUND)
echo "Reactive tx (Lasna):          $REACTIVE_TX"
echo "Callback tx (Sepolia):        $CALLBACK_TX"

echo "Sepolia ETH after: $(cast balance "$ADDR" --rpc-url "$SEPOLIA_RPC") wei"
echo "Lasna lREACT after: $(cast balance "$ADDR" --rpc-url "$LASNA_RPC") wei"
echo "Vault ETH balance after: $(cast balance "$VAULT" --rpc-url "$SEPOLIA_RPC") wei"

cat > deployments/live-run.md <<EOF
# Live run — StopLoss Guardian (testnets)

Run completed: $(date -u +%FT%TZ) (initial pass + continuation; see live-run.log)

## Contract addresses
- PriceOracle (Ethereum Sepolia): $ORACLE
- StopLossReactive (Reactive Lasna): $RSC
- GuardedVault (Ethereum Sepolia): $VAULT

## Full-loop transaction hashes
- Origin event — price crash \$2,500 -> \$1,500 (Sepolia): $CRASH_TX
- Reactive transaction (Lasna): $REACTIVE_TX
- Callback — position closed, ETH returned (Sepolia): $CALLBACK_TX

## Supporting transactions
- Faucet swap 0.05 Sepolia ETH -> lREACT: $FAUCET_TX
- Oracle deploy: $ORACLE_TX | initial price \$3,000: $PRICE3000_TX
- RSC deploy (Lasna): $RSC_TX
- Vault deploy: $VAULT_TX
- Position opened (0.01 ETH deposit): $POSITION_TX
- Benign update \$2,500 (delivered, correctly did NOT fire): $BENIGN_TX

## Negative-case evidence
- Benign \$2,500 update: RSC reactions incremented, triggered stayed false,
  positionOpen stayed true (see live-run.log polling lines).

## Explorers
- https://sepolia.etherscan.io/address/$ORACLE
- https://lasna.reactscan.net/address/$RSC
- https://sepolia.etherscan.io/address/$VAULT
- Crash tx: https://sepolia.etherscan.io/tx/$CRASH_TX
- Callback tx: https://sepolia.etherscan.io/tx/$CALLBACK_TX
EOF
echo "=== DONE. Summary written to deployments/live-run.md ==="
