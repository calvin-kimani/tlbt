// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @title ITimeLockVault - Interface for TimeLock Vault Protocol
/// @author Calvin Kimani
interface ITimeLockVault {
    // ──────────────────── Structs ────────────────────

    struct Bond {
        uint256 id;
        address depositor;
        address owner;
        uint256 amount;
        uint256 maturityTimestamp;
        address depositToken;
    }

    struct DepositorInfo {
        uint256 unlockTimestamp;
        uint256 bondedAmount;
    }

    // ──────────────────── Events ────────────────────

    event Deposit(
        address indexed depositor,
        address indexed token,
        uint256 amount,
        uint256 feeBondIssued,
        uint256 netDeposit,
        uint256 newTLBTBalance
    );

    event TLBTMinted(address indexed depositor, uint256 amount, uint256 totalBalance);

    event TLBIssued(
        address indexed issuer, address indexed recipient, uint256 amount, uint256 maturityTimestamp
    );

    event TLBRedeemed(address indexed redeemer, uint256 amount, address indexed toAddress);

    event VaultFeeBondIssued(address indexed vault, uint256 amount, bool immediateMaturity);

    event UnlockExtended(address indexed depositor, uint256 oldTimestamp, uint256 newTimestamp);

    event WithdrawalBondIssued(address indexed depositor, uint256 amount, bool immediateMaturity);

    event TLBTransferred(
        address indexed sender, address indexed recipient, uint256 amount, uint256 tlbtFeeCharged
    );

    // ──────────────────── Errors ────────────────────

    error InvalidToken();
    error ZeroAmount();
    error InsufficientFreeBalance();
    error BondNotMature();
    error NotBondOwner();
    error NotBondDepositor();
    error InvalidTimestamp();
    error TimestampNotExtended();
    error InsufficientTLBTForFee();
    error BondDoesNotExist();
    error ZeroAddress();
    error LockPeriodRequired();
}
