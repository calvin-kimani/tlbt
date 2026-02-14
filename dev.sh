#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
FRONTEND="$ROOT/frontend"
ANVIL_PID=""

cleanup() {
    if [ -n "$ANVIL_PID" ]; then
        echo "Stopping Anvil (PID $ANVIL_PID)..."
        kill "$ANVIL_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "==> Starting Anvil..."
anvil --chain-id 31337 --block-time 1 &
ANVIL_PID=$!
sleep 2

# Anvil account #0 private key
PRIVATE_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"

echo "==> Deploying contracts..."
OUTPUT=$(forge script script/DeployLocal.s.sol:DeployLocal \
    --rpc-url http://127.0.0.1:8545 \
    --private-key "$PRIVATE_KEY" \
    --broadcast \
    2>&1)

echo "$OUTPUT"

# Parse deployed addresses from logs
USDC=$(echo "$OUTPUT" | grep "USDC:" | head -1 | awk '{print $NF}')
USDT=$(echo "$OUTPUT" | grep "USDT:" | head -1 | awk '{print $NF}')
VAULT=$(echo "$OUTPUT" | grep "Vault Proxy:" | awk '{print $NF}')
TLBT=$(echo "$OUTPUT" | grep "TLBT:" | awk '{print $NF}')
TLB=$(echo "$OUTPUT" | grep "TLB:" | awk '{print $NF}')

echo ""
echo "==> Writing frontend/.env..."
cat > "$FRONTEND/.env" <<EOF
VITE_VAULT_ADDRESS=$VAULT
VITE_TLBT_ADDRESS=$TLBT
VITE_TLB_ADDRESS=$TLB
VITE_USDC_ADDRESS=$USDC
VITE_USDT_ADDRESS=$USDT
VITE_CHAIN_ID=31337
EOF

cat "$FRONTEND/.env"

echo ""
echo "==> Starting frontend dev server..."
echo ""
echo "============================================"
echo "  Import this private key into MetaMask:"
echo "  $PRIVATE_KEY"
echo ""
echo "  Account: 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
echo "  Balance: 100,000 USDC + 100,000 USDT"
echo ""
echo "  MetaMask network settings:"
echo "    RPC URL:  http://127.0.0.1:8545"
echo "    Chain ID: 31337"
echo "    Currency: ETH"
echo "============================================"
echo ""

cd "$FRONTEND" && bun run dev
