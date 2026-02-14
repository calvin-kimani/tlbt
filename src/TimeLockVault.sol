// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {TLBT} from "./TLBT.sol";
import {TLB} from "./TLB.sol";
import {ITimeLockVault} from "./interfaces/ITimeLockVault.sol";

/// @title TimeLockVault - Stablecoin vault with time-locked deposits and tradable bonds
/// @author Calvin Kimani
/// @notice Deposits mint TLBT (non-tradable). Depositors issue TLB bonds against free balance.
///         Withdrawals and fees produce immediate-maturity TLB. Only mature TLB can be redeemed.
contract TimeLockVault is ITimeLockVault, UUPSUpgradeable, OwnableUpgradeable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // ──────────────────── Constants ────────────────────

    uint256 public constant DEPOSIT_FEE_BPS = 100; // 1% = 100 basis points
    uint256 public constant BPS_DENOMINATOR = 10_000;

    // ──────────────────── State ────────────────────

    TLBT public tlbt;
    TLB public tlb;
    IERC20 public usdc;
    IERC20 public usdt;

    mapping(address => DepositorInfo) public depositors;

    /// @notice Accumulated fees per token, claimable by vault owner.
    mapping(address => uint256) public accumulatedFees;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address _usdc, address _usdt, address _tlbt, address _tlb, address _owner)
        external
        initializer
    {
        if (_usdc == address(0) || _usdt == address(0) || _tlbt == address(0) || _tlb == address(0) || _owner == address(0)) {
            revert ZeroAddress();
        }

        __Ownable_init(_owner);

        usdc = IERC20(_usdc);
        usdt = IERC20(_usdt);
        tlbt = TLBT(_tlbt);
        tlb = TLB(_tlb);

        // Authorize the TLB contract to burn/mint TLBT for transfer fees
        tlbt.setTLB(_tlb);
    }

    // ──────────────────── Deposit ────────────────────

    /// @notice Deposit USDC or USDT. 1% fee is retained by the vault for the owner.
    ///         Remaining amount is credited as TLBT to depositor.
    ///         First-time depositors must specify a lock period in days.
    /// @param token Address of USDC or USDT
    /// @param amount Amount to deposit (before fee)
    /// @param lockDays Lock period in days (required on first deposit, ignored after)
    function deposit(address token, uint256 amount, uint256 lockDays) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        _validateToken(token);

        DepositorInfo storage info = depositors[msg.sender];

        // First deposit: must set a lock period
        if (info.unlockTimestamp == 0) {
            if (lockDays == 0) revert LockPeriodRequired();
            info.unlockTimestamp = block.timestamp + (lockDays * 1 days);
            emit UnlockExtended(msg.sender, 0, info.unlockTimestamp);
        }

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        uint256 fee = (amount * DEPOSIT_FEE_BPS) / BPS_DENOMINATOR;
        uint256 netDeposit = amount - fee;

        // Accumulate fee for owner to claim later
        accumulatedFees[token] += fee;

        // Mint TLBT for net deposit only
        tlbt.mint(msg.sender, netDeposit);

        emit TLBTMinted(msg.sender, netDeposit, tlbt.balanceOf(msg.sender));
        emit VaultFeeBondIssued(address(this), fee, true);
        emit Deposit(msg.sender, token, amount, fee, netDeposit, tlbt.balanceOf(msg.sender));
    }

    // ──────────────────── Bond Issuance ────────────────────

    /// @notice Issue TLB bonds to a recipient using free balance.
    /// @param recipient Bond recipient
    /// @param amount Amount of TLB to issue
    function issueBond(address recipient, uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (recipient == address(0)) revert ZeroAddress();

        DepositorInfo storage info = depositors[msg.sender];
        uint256 freeBalance = tlbt.balanceOf(msg.sender) - info.bondedAmount;
        if (amount > freeBalance) revert InsufficientFreeBalance();

        info.bondedAmount += amount;

        // Use the depositor's current unlock timestamp as bond maturity
        // If no unlock timestamp set, bonds mature immediately (timestamp 0 < block.timestamp)
        uint256 maturity = info.unlockTimestamp;

        // We need to know which token backs this bond. For simplicity, use USDC as default.
        // In production, depositor should specify or we track per-deposit token.
        // Here we issue a generic bond — redemption checks vault's balance of either token.
        tlb.mintBond(recipient, msg.sender, amount, maturity, address(0));

        emit TLBIssued(msg.sender, recipient, amount, maturity);
    }

    // ──────────────────── Bond Redemption ────────────────────

    /// @notice Redeem a mature TLB bond for the underlying stablecoin.
    /// @param bondId The bond to redeem
    /// @param toAddress Address to receive the stablecoins
    function redeemBond(uint256 bondId, address toAddress) external nonReentrant {
        if (toAddress == address(0)) revert ZeroAddress();

        TLB.Bond memory bond = tlb.getBond(bondId);
        if (bond.amount == 0) revert BondDoesNotExist();
        if (bond.owner != msg.sender) revert NotBondOwner();
        if (block.timestamp < bond.maturityTimestamp) revert BondNotMature();

        uint256 amount = bond.amount;
        address depositor = bond.depositor;

        // Burn the bond
        tlb.burnBond(bondId);

        // Decrease depositor's bonded amount
        depositors[depositor].bondedAmount -= amount;

        // Burn the corresponding TLBT from depositor
        tlbt.burn(depositor, amount);

        // Transfer stablecoins to redeemer
        address payToken = bond.depositToken;
        if (payToken == address(0)) {
            // Fallback: try USDC first, then USDT
            if (usdc.balanceOf(address(this)) >= amount) {
                payToken = address(usdc);
            } else {
                payToken = address(usdt);
            }
        }
        IERC20(payToken).safeTransfer(toAddress, amount);

        emit TLBRedeemed(msg.sender, amount, toAddress);
    }

    // ──────────────────── Bond Buyback ────────────────────

    /// @notice Depositor buys back a TLB bond from its holder.
    ///         The bond holder must have approved this contract (via TLB allowance) for the bond amount.
    /// @param bondId The bond to buy back
    function buyBackBond(uint256 bondId) external nonReentrant {
        TLB.Bond memory bond = tlb.getBond(bondId);
        if (bond.amount == 0) revert BondDoesNotExist();
        if (bond.depositor != msg.sender) revert NotBondDepositor();

        uint256 amount = bond.amount;

        // Burn the bond (transfers from holder, so holder must have approved vault or depositor)
        tlb.burnBond(bondId);

        // Restore depositor's free balance
        depositors[msg.sender].bondedAmount -= amount;

        emit TLBRedeemed(msg.sender, amount, msg.sender);
    }

    // ──────────────────── Extension ────────────────────

    /// @notice Extend the depositor's unlock timestamp. Only affects new deposits/free balance.
    ///         Existing TLB bonds are unaffected.
    /// @param newTimestamp New unlock timestamp (must be > current)
    function extendUnlock(uint256 newTimestamp) external {
        DepositorInfo storage info = depositors[msg.sender];
        if (newTimestamp <= info.unlockTimestamp) revert TimestampNotExtended();

        uint256 oldTimestamp = info.unlockTimestamp;
        info.unlockTimestamp = newTimestamp;

        emit UnlockExtended(msg.sender, oldTimestamp, newTimestamp);
    }

    // ──────────────────── Withdrawal ────────────────────

    /// @notice Withdraw free TLBT balance by minting immediate-maturity TLB.
    /// @param amount Amount to withdraw
    function withdraw(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();

        DepositorInfo storage info = depositors[msg.sender];
        uint256 freeBalance = tlbt.balanceOf(msg.sender) - info.bondedAmount;
        if (amount > freeBalance) revert InsufficientFreeBalance();

        // Increase bonded amount (will be decreased on redemption)
        info.bondedAmount += amount;

        // Mint immediate-maturity TLB for depositor
        // Use address(0) for depositToken — redemption will pick available stablecoin
        tlb.mintBond(msg.sender, msg.sender, amount, block.timestamp, address(0));

        emit WithdrawalBondIssued(msg.sender, amount, true);
    }

    // ──────────────────── Admin ────────────────────

    /// @notice Set the TLBT fee charged on TLB transfers.
    function setTransferFee(uint256 fee) external onlyOwner {
        tlb.setTransferFee(fee, owner());
    }

    /// @notice Claim accumulated deposit fees for a given token.
    /// @param token The stablecoin address (USDC or USDT)
    function claimFees(address token) external onlyOwner nonReentrant {
        _validateToken(token);
        uint256 amount = accumulatedFees[token];
        if (amount == 0) revert ZeroAmount();

        accumulatedFees[token] = 0;
        IERC20(token).safeTransfer(owner(), amount);

        emit VaultFeeBondIssued(address(this), amount, true);
    }

    // ──────────────────── Views ────────────────────

    /// @notice Get depositor's free balance (TLBT not committed to bonds).
    function getFreeBalance(address depositor) external view returns (uint256) {
        return tlbt.balanceOf(depositor) - depositors[depositor].bondedAmount;
    }

    /// @notice Get depositor info.
    function getDepositorInfo(address depositor) external view returns (DepositorInfo memory) {
        return depositors[depositor];
    }

    // ──────────────────── Internals ────────────────────

    function _validateToken(address token) internal view {
        if (token != address(usdc) && token != address(usdt)) revert InvalidToken();
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}
}
