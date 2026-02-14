# TimeLock Vault Protocol

A Solidity protocol for **enforced savings** with stablecoins. Users lock USDC/USDT with a time commitment and can issue tradable bonds against their locked balance when they need liquidity.

## How It Works

1. **Deposit** stablecoins (USDC or USDT) with a lock period
2. Receive **TLBT** (non-tradable) representing your locked balance
3. **Issue bonds** (TLB) against your balance — tradable ERC-20 tokens tied to your unlock date
4. Bond holders **redeem** after maturity to receive the underlying stablecoins
5. **Withdraw** at any time by minting an immediate-maturity bond

The core idea: you commit to a savings period. If you need liquidity before maturity, you issue bonds that someone else can buy and redeem later — you don't break your commitment, you just transfer the claim.

## Architecture

```
┌─────────────────────────────────────────────────┐
│               TimeLockVault (UUPS Proxy)         │
│                                                  │
│  deposit()  issueBond()  redeemBond()  withdraw()│
│       │          │            │            │     │
│       ▼          ▼            ▼            ▼     │
│   ┌──────┐  ┌──────┐    ┌──────┐     ┌──────┐   │
│   │ TLBT │  │ TLB  │    │ TLB  │     │ TLB  │   │
│   │ mint │  │ mint │    │ burn │     │ mint │   │
│   └──────┘  └──────┘    └──────┘     └──────┘   │
│                                                  │
│  Holds: USDC, USDT          Owner: fee claims    │
└─────────────────────────────────────────────────┘
```

### Contracts

| Contract | Type | Description |
|----------|------|-------------|
| **TimeLockVault** | UUPS Upgradeable | Main vault — holds stablecoins, manages deposits, bonds, redemptions |
| **TLBT** | ERC-20 (non-tradable) | 1:1 deposit tracking token. Only vault and TLB can mint/burn. Peer-to-peer transfers are blocked |
| **TLB** | ERC-20 (tradable) | Bond token with per-bond tracking. Each bond has a unique ID, depositor, owner, amount, and maturity |

### TLBT — Time-Lock Balance Token

```solidity
contract TLBT is ERC20 {
    address public immutable vault;
    address public tlb;

    modifier onlyAuthorized() {
        if (msg.sender != vault && msg.sender != tlb) revert OnlyAuthorized();
        _;
    }

    function mint(address to, uint256 amount) external onlyAuthorized;
    function burn(address from, uint256 amount) external onlyAuthorized;

    // All peer-to-peer transfers are blocked
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) {
            revert TransferDisabled();
        }
        super._update(from, to, value);
    }
}
```

- Minted on deposit (net of 1% fee)
- Burned on bond redemption
- Cannot be transferred between users — purely internal accounting
- Only the vault and TLB contracts are authorized to mint/burn

### TLB — Time-Lock Bond

Each bond is a struct tracked by ID:

```solidity
struct Bond {
    uint256 id;
    address depositor;       // who issued the bond
    address owner;           // who currently holds it
    uint256 amount;
    uint256 maturityTimestamp;
    address depositToken;
}
```

**FIFO transfers:** When transferring TLB via `transfer()`, bonds are selected earliest-maturity-first. If a transfer partially consumes a bond, it splits into two — one for the recipient, one remaining with the sender.

**Specific bond transfers:** `transferBond(bondId, to)` transfers an entire bond by ID.

**Transfer fee:** An optional TLBT fee can be charged on TLB transfers, configurable by the vault owner. The fee is burned from the sender's TLBT balance and minted to the fee recipient.

## Protocol Flows

### Deposit

```
User sends 1000 USDC with 90-day lock
  → 10 USDC (1%) accumulated as vault fees
  → 990 TLBT minted to user
  → User's unlock timestamp set to now + 90 days
```

### Bond Issuance

```
Depositor issues 500 TLB to recipient
  → 500 of depositor's free balance becomes bonded
  → Bond minted with maturity = depositor's unlock timestamp
  → Recipient can trade or hold the bond
```

### Redemption

```
Bond holder redeems 500 TLB bond after maturity
  → Bond burned
  → 500 TLBT burned from depositor
  → 500 USDC/USDT transferred to bond holder
```

### Buyback

```
Depositor buys back their own bond (any time, no maturity requirement)
  → Bond burned
  → Depositor's free balance restored
  → No stablecoins move
```

### Withdrawal

```
Depositor withdraws 200 from free balance
  → Immediate-maturity TLB minted to depositor
  → Depositor redeems it instantly for 200 USDC/USDT
```

### Unlock Extension

```
Depositor extends unlock to a later date
  → Only affects future bonds
  → Existing bonds keep their original maturity
```

## Fee Structure

| Fee | Amount | When | Recipient |
|-----|--------|------|-----------|
| Deposit fee | 1% (100 bps) | On each deposit | Vault owner (via `claimFees`) |
| Transfer fee | Owner-configurable | On TLB transfer | Fee recipient (set by owner) |

## Sepolia Deployment

| Contract | Address |
|----------|---------|
| Vault Proxy | [`0xfc832Cb5498334c882C6e02e1cB79A9C1524d892`](https://sepolia.etherscan.io/address/0xfc832Cb5498334c882C6e02e1cB79A9C1524d892) |
| Vault Implementation | [`0x8C3B407dC455e10a29a229A295a37212672B06B1`](https://sepolia.etherscan.io/address/0x8C3B407dC455e10a29a229A295a37212672B06B1) |
| TLBT | [`0xA79f823045F52522ac9f3334214970b1f02D63AD`](https://sepolia.etherscan.io/address/0xA79f823045F52522ac9f3334214970b1f02D63AD) |
| TLB | [`0x436BfDfb844eE95304Ed8E28Becf4c75e19c2cBb`](https://sepolia.etherscan.io/address/0x436BfDfb844eE95304Ed8E28Becf4c75e19c2cBb) |

Network: Sepolia (Chain ID: 11155111)

## Build & Test

```sh
# Install dependencies
forge install

# Build
forge build

# Run tests (43 tests)
forge test -vvv

# Format
forge fmt
```

## Deploy

### Local (Anvil)

```sh
anvil &
forge script script/DeployLocal.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

### Sepolia

```sh
export USDC_ADDRESS=0x...
export USDT_ADDRESS=0x...
export OWNER_ADDRESS=0x...

forge script script/Deploy.s.sol --rpc-url $SEPOLIA_RPC --broadcast --private-key $DEPLOYER_PRIVATE_KEY
```

### Mainnet

Same as Sepolia — use mainnet RPC URL and real USDC/USDT addresses:
- USDC: `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`
- USDT: `0xdAC17F958D2ee523a2206206994597C13D831ec7`

## Frontend

SvelteKit app with wallet integration via [viem](https://viem.sh).

```sh
cd frontend
bun install
bun run dev
```

**Stack:** Svelte 5, SvelteKit, TypeScript, Tailwind CSS v4, viem

Configure contract addresses in `frontend/.env`:

```
VITE_VAULT_ADDRESS=0x...
VITE_TLBT_ADDRESS=0x...
VITE_TLB_ADDRESS=0x...
VITE_USDC_ADDRESS=0x...
VITE_USDT_ADDRESS=0x...
VITE_CHAIN_ID=11155111
```

## Project Structure

```
src/
  TimeLockVault.sol              # Main vault (UUPS upgradeable)
  TLBT.sol                       # Non-tradable deposit token
  TLB.sol                        # Tradable bond token
  interfaces/ITimeLockVault.sol  # Events, errors, structs
script/
  Deploy.s.sol                   # Production deployment
  DeployLocal.s.sol              # Anvil deployment (with mock tokens)
  DeploySepolia.s.sol            # Sepolia deployment (with mock tokens)
test/
  TimeLockVault.t.sol            # 43 tests
  mocks/MockERC20.sol            # Mock stablecoins
frontend/
  src/routes/+page.svelte        # Main UI
  src/lib/wallet.svelte.ts       # Wallet state management
  src/lib/contracts.ts           # Addresses and ABIs
  src/lib/abi/                   # Contract ABIs
```

## Dependencies

- [OpenZeppelin Contracts v5.5](https://github.com/OpenZeppelin/openzeppelin-contracts) — ERC-20, SafeERC20, ReentrancyGuard, UUPS
- [OpenZeppelin Contracts Upgradeable v5.5](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable) — OwnableUpgradeable, UUPSUpgradeable
- [Foundry](https://book.getfoundry.sh/) — Build, test, deploy

## CI

GitHub Actions runs on every push and PR:
- `forge fmt --check` — formatting
- `forge build --sizes` — compilation
- `forge test -vvv` — all 43 tests

## License

MIT

## Author

Calvin Kimani
