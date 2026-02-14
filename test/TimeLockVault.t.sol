// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test, console} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {TimeLockVault} from "../src/TimeLockVault.sol";
import {TLBT} from "../src/TLBT.sol";
import {TLB} from "../src/TLB.sol";
import {ITimeLockVault} from "../src/interfaces/ITimeLockVault.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TimeLockVaultTest is Test {
    TimeLockVault public vault;
    TLBT public tlbt;
    TLB public tlb;
    MockERC20 public usdc;
    MockERC20 public usdt;

    address public owner = makeAddr("owner");
    address public depositor1 = makeAddr("depositor1");
    address public depositor2 = makeAddr("depositor2");
    address public bondHolder = makeAddr("bondHolder");
    address public recipient = makeAddr("recipient");

    uint256 constant DEPOSIT_AMOUNT = 1000e6; // 1000 USDC (6 decimals)
    uint256 constant FEE_BPS = 100; // 1%

    function setUp() public {
        // Deploy mock stablecoins
        usdc = new MockERC20("USD Coin", "USDC", 6);
        usdt = new MockERC20("Tether USD", "USDT", 6);

        // Deploy vault implementation
        TimeLockVault vaultImpl = new TimeLockVault();

        // Deploy proxy (empty init data)
        ERC1967Proxy proxy = new ERC1967Proxy(address(vaultImpl), "");
        address vaultProxy = address(proxy);

        // Deploy TLBT and TLB pointing to vault proxy
        tlbt = new TLBT(vaultProxy);
        tlb = new TLB(vaultProxy, address(tlbt));

        // Initialize vault
        TimeLockVault(vaultProxy).initialize(
            address(usdc), address(usdt), address(tlbt), address(tlb), owner
        );
        vault = TimeLockVault(vaultProxy);

        // Fund depositors
        usdc.mint(depositor1, 100_000e6);
        usdc.mint(depositor2, 100_000e6);
        usdt.mint(depositor1, 100_000e6);

        // Approve vault
        vm.prank(depositor1);
        usdc.approve(address(vault), type(uint256).max);
        vm.prank(depositor1);
        usdt.approve(address(vault), type(uint256).max);
        vm.prank(depositor2);
        usdc.approve(address(vault), type(uint256).max);
    }

    // ═══════════════════════════════════════════════════
    //                  DEPOSIT TESTS
    // ═══════════════════════════════════════════════════

    function test_deposit_usdc() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 fee = (DEPOSIT_AMOUNT * FEE_BPS) / 10_000; // 10e6
        uint256 netDeposit = DEPOSIT_AMOUNT - fee; // 990e6

        // Depositor gets TLBT for net deposit only
        assertEq(tlbt.balanceOf(depositor1), netDeposit);

        // Vault holds the stablecoins
        assertEq(usdc.balanceOf(address(vault)), DEPOSIT_AMOUNT);

        // Fee accumulated in vault, no TLB minted to owner
        assertEq(vault.accumulatedFees(address(usdc)), fee);
        assertEq(tlb.balanceOf(owner), 0);

        // Free balance = TLBT balance (no bonded amount from fees anymore)
        assertEq(vault.getFreeBalance(depositor1), netDeposit);
    }

    function test_deposit_usdt() public {
        vm.prank(depositor1);
        vault.deposit(address(usdt), DEPOSIT_AMOUNT, 30);

        uint256 fee = (DEPOSIT_AMOUNT * FEE_BPS) / 10_000;
        uint256 netDeposit = DEPOSIT_AMOUNT - fee;

        assertEq(tlbt.balanceOf(depositor1), netDeposit);
        assertEq(usdt.balanceOf(address(vault)), DEPOSIT_AMOUNT);
        assertEq(vault.accumulatedFees(address(usdt)), fee);
        assertEq(vault.getFreeBalance(depositor1), netDeposit);
    }

    function test_deposit_reverts_invalid_token() public {
        MockERC20 fakeToken = new MockERC20("Fake", "FAKE", 6);
        fakeToken.mint(depositor1, DEPOSIT_AMOUNT);
        vm.prank(depositor1);
        fakeToken.approve(address(vault), DEPOSIT_AMOUNT);

        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.InvalidToken.selector);
        vault.deposit(address(fakeToken), DEPOSIT_AMOUNT, 30);
    }

    function test_deposit_reverts_zero_amount() public {
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.ZeroAmount.selector);
        vault.deposit(address(usdc), 0, 30);
    }

    function test_deposit_reverts_no_lock_period_on_first_deposit() public {
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.LockPeriodRequired.selector);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 0);
    }

    function test_deposit_ignores_lock_days_on_subsequent_deposit() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 unlockBefore = vault.getDepositorInfo(depositor1).unlockTimestamp;

        // Second deposit with lockDays=0 should succeed (ignored)
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 0);

        // Unlock timestamp unchanged
        assertEq(vault.getDepositorInfo(depositor1).unlockTimestamp, unlockBefore);
    }

    function test_deposit_emits_events() public {
        uint256 fee = (DEPOSIT_AMOUNT * FEE_BPS) / 10_000;

        vm.prank(depositor1);
        vm.expectEmit(true, true, false, true);
        emit ITimeLockVault.VaultFeeBondIssued(address(vault), fee, true);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);
    }

    function test_multiple_deposits() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 netPerDeposit = DEPOSIT_AMOUNT - (DEPOSIT_AMOUNT * FEE_BPS) / 10_000;
        assertEq(tlbt.balanceOf(depositor1), 2 * netPerDeposit);
        assertEq(vault.getFreeBalance(depositor1), 2 * netPerDeposit);
    }

    // ═══════════════════════════════════════════════════
    //                BOND ISSUANCE TESTS
    // ═══════════════════════════════════════════════════

    function test_issueBond() public {
        // Deposit first
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 freeBalance = vault.getFreeBalance(depositor1);
        uint256 bondAmount = freeBalance / 2;

        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        assertEq(tlb.balanceOf(bondHolder), bondAmount);
        assertEq(vault.getFreeBalance(depositor1), freeBalance - bondAmount);
    }

    function test_issueBond_with_unlock_timestamp() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // Extend unlock to 60 days from now (deposit already set 30 days)
        uint256 unlockTime = block.timestamp + 60 days;
        vm.prank(depositor1);
        vault.extendUnlock(unlockTime);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        // Bond should have maturity = depositor's unlock timestamp
        uint256[] memory bondIds = tlb.getUserBondIds(bondHolder);
        TLB.Bond memory bond = tlb.getBond(bondIds[0]);
        assertEq(bond.maturityTimestamp, unlockTime);
        assertEq(bond.depositor, depositor1);
        assertEq(bond.amount, bondAmount);
    }

    function test_issueBond_reverts_insufficient_free_balance() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 freeBalance = vault.getFreeBalance(depositor1);

        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.InsufficientFreeBalance.selector);
        vault.issueBond(bondHolder, freeBalance + 1);
    }

    function test_issueBond_reverts_zero_amount() public {
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.ZeroAmount.selector);
        vault.issueBond(bondHolder, 0);
    }

    function test_issueBond_reverts_zero_recipient() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.ZeroAddress.selector);
        vault.issueBond(address(0), 100e6);
    }

    function test_issueBond_emits_event() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        uint256 maturity = block.timestamp + 30 days;

        vm.prank(depositor1);
        vm.expectEmit(true, true, false, true);
        emit ITimeLockVault.TLBIssued(depositor1, bondHolder, bondAmount, maturity);
        vault.issueBond(bondHolder, bondAmount);
    }

    // ═══════════════════════════════════════════════════
    //              BOND REDEMPTION TESTS
    // ═══════════════════════════════════════════════════

    function test_claimFees_usdc() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 fee = (DEPOSIT_AMOUNT * FEE_BPS) / 10_000;
        assertEq(vault.accumulatedFees(address(usdc)), fee);

        uint256 ownerUsdcBefore = usdc.balanceOf(owner);

        vm.prank(owner);
        vault.claimFees(address(usdc));

        assertEq(usdc.balanceOf(owner) - ownerUsdcBefore, fee);
        assertEq(vault.accumulatedFees(address(usdc)), 0);
    }

    function test_redeemBond_after_maturity() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // Deposit already set unlock to 30 days
        uint256 unlockTime = block.timestamp + 30 days;

        // Issue bond
        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory bonds_ = tlb.getUserBondIds(bondHolder);

        // Try to redeem before maturity — should fail
        vm.prank(bondHolder);
        vm.expectRevert(ITimeLockVault.BondNotMature.selector);
        vault.redeemBond(bonds_[0], bondHolder);

        // Warp past maturity
        vm.warp(unlockTime + 1);

        uint256 holderBalBefore = usdc.balanceOf(bondHolder);
        vm.prank(bondHolder);
        vault.redeemBond(bonds_[0], bondHolder);

        assertEq(usdc.balanceOf(bondHolder) - holderBalBefore, bondAmount);
        assertEq(tlb.balanceOf(bondHolder), 0);
    }

    function test_redeemBond_reverts_not_owner() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        vm.prank(depositor1);
        vault.issueBond(bondHolder, 100e6);

        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);

        vm.prank(depositor1); // not the bond owner
        vm.expectRevert(ITimeLockVault.NotBondOwner.selector);
        vault.redeemBond(holderBonds[0], depositor1);
    }

    function test_redeemBond_reverts_nonexistent() public {
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.BondDoesNotExist.selector);
        vault.redeemBond(999, depositor1);
    }

    function test_redeemBond_to_different_address() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);

        // Warp past maturity
        vm.warp(block.timestamp + 30 days + 1);

        vm.prank(bondHolder);
        vault.redeemBond(holderBonds[0], recipient);

        assertEq(usdc.balanceOf(recipient), bondAmount);
    }

    // ═══════════════════════════════════════════════════
    //               BOND BUYBACK TESTS
    // ═══════════════════════════════════════════════════

    function test_buyBackBond() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256 freeBalanceBefore = vault.getFreeBalance(depositor1);
        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);

        // Depositor buys back the bond
        vm.prank(depositor1);
        vault.buyBackBond(holderBonds[0]);

        // Free balance should increase
        assertEq(vault.getFreeBalance(depositor1), freeBalanceBefore + bondAmount);
        // Bond holder loses the TLB
        assertEq(tlb.balanceOf(bondHolder), 0);
    }

    function test_buyBackBond_reverts_not_depositor() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);

        vm.prank(depositor2); // wrong depositor
        vm.expectRevert(ITimeLockVault.NotBondDepositor.selector);
        vault.buyBackBond(holderBonds[0]);
    }

    // ═══════════════════════════════════════════════════
    //               EXTENSION TESTS
    // ═══════════════════════════════════════════════════

    function test_extendUnlock() public {
        uint256 newTimestamp = block.timestamp + 30 days;

        vm.prank(depositor1);
        vm.expectEmit(true, false, false, true);
        emit ITimeLockVault.UnlockExtended(depositor1, 0, newTimestamp);
        vault.extendUnlock(newTimestamp);

        ITimeLockVault.DepositorInfo memory info = vault.getDepositorInfo(depositor1);
        assertEq(info.unlockTimestamp, newTimestamp);
    }

    function test_extendUnlock_reverts_not_extended() public {
        uint256 timestamp1 = block.timestamp + 30 days;
        vm.prank(depositor1);
        vault.extendUnlock(timestamp1);

        // Try to set a lower timestamp
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.TimestampNotExtended.selector);
        vault.extendUnlock(timestamp1 - 1);

        // Same timestamp should also fail
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.TimestampNotExtended.selector);
        vault.extendUnlock(timestamp1);
    }

    function test_extension_does_not_affect_existing_bonds() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // Deposit already set unlock to 30 days
        uint256 unlock1 = block.timestamp + 30 days;

        // Issue bond — maturity = unlock1
        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);
        TLB.Bond memory bondBefore = tlb.getBond(holderBonds[0]);
        assertEq(bondBefore.maturityTimestamp, unlock1);

        // Extend unlock to much later
        uint256 unlock2 = block.timestamp + 365 days;
        vm.prank(depositor1);
        vault.extendUnlock(unlock2);

        // Existing bond's maturity is unchanged
        TLB.Bond memory bondAfter = tlb.getBond(holderBonds[0]);
        assertEq(bondAfter.maturityTimestamp, unlock1);

        // New bond gets the new maturity
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory holderBonds2 = tlb.getUserBondIds(bondHolder);
        TLB.Bond memory newBond = tlb.getBond(holderBonds2[1]);
        assertEq(newBond.maturityTimestamp, unlock2);
    }

    // ═══════════════════════════════════════════════════
    //              WITHDRAWAL TESTS
    // ═══════════════════════════════════════════════════

    function test_withdraw() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 freeBalance = vault.getFreeBalance(depositor1);
        uint256 withdrawAmount = freeBalance / 2;

        vm.prank(depositor1);
        vault.withdraw(withdrawAmount);

        // Should have minted an immediate-maturity TLB
        uint256[] memory depositorBonds = tlb.getUserBondIds(depositor1);
        assertGt(depositorBonds.length, 0);

        TLB.Bond memory bond = tlb.getBond(depositorBonds[0]);
        assertEq(bond.amount, withdrawAmount);
        assertLe(bond.maturityTimestamp, block.timestamp); // immediate maturity

        // Free balance decreased
        assertEq(vault.getFreeBalance(depositor1), freeBalance - withdrawAmount);
    }

    function test_withdraw_and_redeem() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 freeBalance = vault.getFreeBalance(depositor1);

        // Withdraw full free balance
        vm.prank(depositor1);
        vault.withdraw(freeBalance);

        // Redeem the immediate-maturity TLB
        uint256[] memory depositorBonds = tlb.getUserBondIds(depositor1);
        uint256 usdcBefore = usdc.balanceOf(depositor1);

        vm.prank(depositor1);
        vault.redeemBond(depositorBonds[0], depositor1);

        assertEq(usdc.balanceOf(depositor1) - usdcBefore, freeBalance);
    }

    function test_withdraw_reverts_insufficient_free_balance() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 freeBalance = vault.getFreeBalance(depositor1);

        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.InsufficientFreeBalance.selector);
        vault.withdraw(freeBalance + 1);
    }

    function test_withdraw_reverts_zero_amount() public {
        vm.prank(depositor1);
        vm.expectRevert(ITimeLockVault.ZeroAmount.selector);
        vault.withdraw(0);
    }

    // ═══════════════════════════════════════════════════
    //              TLB TRANSFER TESTS
    // ═══════════════════════════════════════════════════

    function test_tlb_transfer() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        // Bond holder transfers TLB to recipient
        vm.prank(bondHolder);
        tlb.transfer(recipient, bondAmount);

        assertEq(tlb.balanceOf(bondHolder), 0);
        assertEq(tlb.balanceOf(recipient), bondAmount);

        // Recipient should now own the bond
        uint256[] memory recipientBonds = tlb.getUserBondIds(recipient);
        assertEq(recipientBonds.length, 1);
    }

    function test_tlb_transfer_fifo_earliest_maturity_first() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // First bond: maturity = 30 days (set by deposit)
        uint256 maturity1 = block.timestamp + 30 days;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, 50e6);

        // Extend unlock and issue bond with later maturity
        vm.prank(depositor1);
        vault.extendUnlock(block.timestamp + 60 days);
        vm.prank(depositor1);
        vault.issueBond(bondHolder, 50e6);

        // Bond holder has 2 bonds: one with maturity ~30 days, one with maturity ~60 days
        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);
        assertEq(holderBonds.length, 2);

        // Transfer 50 — should transfer the earliest maturity bond first
        vm.prank(bondHolder);
        tlb.transfer(recipient, 50e6);

        uint256[] memory recipientBonds = tlb.getUserBondIds(recipient);
        TLB.Bond memory transferred = tlb.getBond(recipientBonds[0]);
        assertEq(transferred.maturityTimestamp, maturity1); // earliest maturity was transferred
    }

    function test_tlb_transfer_bond_splitting() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        vm.prank(depositor1);
        vault.issueBond(bondHolder, 100e6);

        // Transfer partial amount — should split the bond
        vm.prank(bondHolder);
        tlb.transfer(recipient, 30e6);

        assertEq(tlb.balanceOf(bondHolder), 70e6);
        assertEq(tlb.balanceOf(recipient), 30e6);

        // Original bond should be reduced
        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);
        TLB.Bond memory remaining = tlb.getBond(holderBonds[0]);
        assertEq(remaining.amount, 70e6);

        // New split bond for recipient
        uint256[] memory recipientBonds = tlb.getUserBondIds(recipient);
        TLB.Bond memory split = tlb.getBond(recipientBonds[0]);
        assertEq(split.amount, 30e6);
    }

    function test_tlb_transferBond() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        uint256[] memory holderBonds = tlb.getUserBondIds(bondHolder);

        vm.prank(bondHolder);
        tlb.transferBond(holderBonds[0], recipient);

        assertEq(tlb.balanceOf(bondHolder), 0);
        assertEq(tlb.balanceOf(recipient), bondAmount);
    }

    function test_tlb_transferFrom_with_approval() public {
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        // Approve recipient to transfer
        vm.prank(bondHolder);
        tlb.approve(recipient, bondAmount);

        // Recipient transfers on behalf of bond holder
        vm.prank(recipient);
        tlb.transferFrom(bondHolder, recipient, bondAmount);

        assertEq(tlb.balanceOf(recipient), bondAmount);
        assertEq(tlb.balanceOf(bondHolder), 0);
    }

    // ═══════════════════════════════════════════════════
    //            TLBT TRANSFER FEE TESTS
    // ═══════════════════════════════════════════════════

    function test_transfer_fee_on_tlb_transfer() public {
        uint256 fee = 1e6; // 1 TLBT fee
        vm.prank(owner);
        vault.setTransferFee(fee);

        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        // Bond holder doesn't have TLBT, so transfer should revert
        vm.prank(bondHolder);
        vm.expectRevert();
        tlb.transfer(recipient, bondAmount);
    }

    function test_transfer_fee_paid_when_sufficient_tlbt() public {
        uint256 fee = 1e6;
        vm.prank(owner);
        vault.setTransferFee(fee);

        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // Issue bond to depositor1 (who has TLBT)
        uint256 bondAmount = 100e6;
        vm.prank(depositor1);
        vault.issueBond(depositor1, bondAmount);

        uint256 tlbtBefore = tlbt.balanceOf(depositor1);
        uint256 ownerTlbtBefore = tlbt.balanceOf(owner);

        // Transfer TLB from depositor1 (who has TLBT to pay fee)
        vm.prank(depositor1);
        tlb.transfer(recipient, bondAmount);

        // Fee was charged
        assertEq(tlbt.balanceOf(depositor1), tlbtBefore - fee);
        assertEq(tlbt.balanceOf(owner), ownerTlbtBefore + fee);
    }

    // ═══════════════════════════════════════════════════
    //            ACCESS CONTROL TESTS
    // ═══════════════════════════════════════════════════

    function test_tlbt_only_vault_can_mint() public {
        vm.prank(depositor1);
        vm.expectRevert(TLBT.OnlyAuthorized.selector);
        tlbt.mint(depositor1, 100e6);
    }

    function test_tlbt_only_vault_can_burn() public {
        vm.prank(depositor1);
        vm.expectRevert(TLBT.OnlyAuthorized.selector);
        tlbt.burn(depositor1, 100e6);
    }

    function test_tlbt_transfer_disabled() public {
        // Deposit to get some TLBT
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        vm.prank(depositor1);
        vm.expectRevert(TLBT.TransferDisabled.selector);
        tlbt.transfer(depositor2, 100e6);
    }

    function test_tlb_only_vault_can_mint_bond() public {
        vm.prank(depositor1);
        vm.expectRevert(TLB.OnlyVault.selector);
        tlb.mintBond(depositor1, depositor1, 100e6, block.timestamp, address(usdc));
    }

    function test_tlb_only_vault_can_burn_bond() public {
        vm.prank(depositor1);
        vm.expectRevert(TLB.OnlyVault.selector);
        tlb.burnBond(1);
    }

    function test_only_owner_can_set_transfer_fee() public {
        vm.prank(depositor1);
        vm.expectRevert();
        vault.setTransferFee(1e6);
    }

    // ═══════════════════════════════════════════════════
    //               UUPS UPGRADE TESTS
    // ═══════════════════════════════════════════════════

    function test_upgrade_only_owner() public {
        TimeLockVault newImpl = new TimeLockVault();

        vm.prank(depositor1);
        vm.expectRevert();
        vault.upgradeToAndCall(address(newImpl), "");

        // Owner can upgrade
        vm.prank(owner);
        vault.upgradeToAndCall(address(newImpl), "");
    }

    function test_state_preserved_after_upgrade() public {
        // Deposit
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 tlbtBefore = tlbt.balanceOf(depositor1);
        uint256 freeBalanceBefore = vault.getFreeBalance(depositor1);

        // Upgrade
        TimeLockVault newImpl = new TimeLockVault();
        vm.prank(owner);
        vault.upgradeToAndCall(address(newImpl), "");

        // State should be preserved
        assertEq(tlbt.balanceOf(depositor1), tlbtBefore);
        assertEq(vault.getFreeBalance(depositor1), freeBalanceBefore);
    }

    // ═══════════════════════════════════════════════════
    //            FULL FLOW INTEGRATION TEST
    // ═══════════════════════════════════════════════════

    function test_full_deposit_bond_wait_redeem_flow() public {
        // 1. Depositor deposits 1000 USDC
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        uint256 fee = (DEPOSIT_AMOUNT * FEE_BPS) / 10_000;
        uint256 netDeposit = DEPOSIT_AMOUNT - fee;

        // 2. Deposit already set unlock to 30 days
        uint256 unlockTime = block.timestamp + 30 days;

        // 3. Issue bond for 500 to bondHolder
        uint256 bondAmount = 500e6;
        vm.prank(depositor1);
        vault.issueBond(bondHolder, bondAmount);

        assertEq(vault.getFreeBalance(depositor1), netDeposit - bondAmount);

        // 4. Bond holder can't redeem yet
        uint256[] memory bonds_ = tlb.getUserBondIds(bondHolder);
        vm.prank(bondHolder);
        vm.expectRevert(ITimeLockVault.BondNotMature.selector);
        vault.redeemBond(bonds_[0], bondHolder);

        // 5. Warp to after maturity
        vm.warp(unlockTime + 1);

        // 6. Bond holder redeems
        uint256 holderUsdcBefore = usdc.balanceOf(bondHolder);
        vm.prank(bondHolder);
        vault.redeemBond(bonds_[0], bondHolder);

        assertEq(usdc.balanceOf(bondHolder) - holderUsdcBefore, bondAmount);

        // 7. Depositor withdraws remaining free balance
        uint256 remaining = vault.getFreeBalance(depositor1);
        vm.prank(depositor1);
        vault.withdraw(remaining);

        // 8. Depositor redeems withdrawal TLB
        uint256[] memory depositorBonds = tlb.getUserBondIds(depositor1);
        uint256 depositorUsdcBefore = usdc.balanceOf(depositor1);
        vm.prank(depositor1);
        vault.redeemBond(depositorBonds[0], depositor1);

        assertEq(usdc.balanceOf(depositor1) - depositorUsdcBefore, remaining);

        // 9. Owner claims accumulated fees
        uint256 ownerUsdcBefore = usdc.balanceOf(owner);
        vm.prank(owner);
        vault.claimFees(address(usdc));

        assertEq(usdc.balanceOf(owner) - ownerUsdcBefore, fee);
    }

    function test_full_deposit_extend_bond_independent() public {
        // Deposit
        vm.prank(depositor1);
        vault.deposit(address(usdc), DEPOSIT_AMOUNT, 30);

        // Deposit already set unlock to 30 days
        uint256 unlock1 = block.timestamp + 30 days;

        // Issue bond A with maturity = unlock1
        vm.prank(depositor1);
        vault.issueBond(bondHolder, 200e6);

        // Extend to much later
        uint256 unlock2 = block.timestamp + 365 days;
        vm.prank(depositor1);
        vault.extendUnlock(unlock2);

        // Issue bond B with maturity = unlock2
        vm.prank(depositor1);
        vault.issueBond(bondHolder, 200e6);

        // Warp to just after unlock1 but before unlock2
        vm.warp(unlock1 + 1);

        uint256[] memory bonds_ = tlb.getUserBondIds(bondHolder);

        // Bond A (maturity = unlock1) should be redeemable
        TLB.Bond memory bondA = tlb.getBond(bonds_[0]);
        assertEq(bondA.maturityTimestamp, unlock1);
        vm.prank(bondHolder);
        vault.redeemBond(bonds_[0], bondHolder);

        // Bond B (maturity = unlock2) should NOT be redeemable yet
        TLB.Bond memory bondB = tlb.getBond(bonds_[1]);
        assertEq(bondB.maturityTimestamp, unlock2);
        vm.prank(bondHolder);
        vm.expectRevert(ITimeLockVault.BondNotMature.selector);
        vault.redeemBond(bonds_[1], bondHolder);
    }
}
