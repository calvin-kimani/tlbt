// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Context} from "@openzeppelin/contracts/utils/Context.sol";
import {TLBT} from "./TLBT.sol";

/// @title TLB - Time-Lock Bond (Tradable ERC20 with per-bond tracking)
/// @author Calvin Kimani
/// @notice Each bond has a unique ID, depositor, amount, and maturity.
///         Implements ERC20 interface where balanceOf = sum of bond amounts.
///         Standard transfer selects bonds FIFO (earliest maturity first) and splits if needed.
contract TLB is Context, IERC20, IERC20Metadata {
    struct Bond {
        uint256 id;
        address depositor;
        address owner;
        uint256 amount;
        uint256 maturityTimestamp;
        address depositToken;
    }

    // ──────────────────── State ────────────────────

    address public immutable vault;
    TLBT public immutable tlbt;

    uint256 public nextBondId;
    uint256 private _totalSupply;

    mapping(uint256 => Bond) public bonds;
    mapping(address => uint256[]) internal _userBondIds;
    mapping(address => uint256) internal _balances;
    mapping(address => mapping(address => uint256)) internal _allowances;

    uint256 public transferFee; // TLBT fee charged on TLB transfers
    address public feeRecipient;

    // ──────────────────── Errors ────────────────────

    error OnlyVault();
    error BondDoesNotExist();
    error InsufficientBalance();
    error InsufficientAllowance();
    error ZeroAddress();

    // ──────────────────── Modifiers ────────────────────

    modifier onlyVault() {
        if (msg.sender != vault) revert OnlyVault();
        _;
    }

    // ──────────────────── Constructor ────────────────────

    constructor(address _vault, address _tlbt) {
        vault = _vault;
        tlbt = TLBT(_tlbt);
        nextBondId = 1;
    }

    // ──────────────────── ERC20 Metadata ────────────────────

    function name() external pure override returns (string memory) {
        return "Time-Lock Bond";
    }

    function symbol() external pure override returns (string memory) {
        return "TLB";
    }

    function decimals() external pure override returns (uint8) {
        return 18;
    }

    // ──────────────────── ERC20 Views ────────────────────

    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }

    function balanceOf(address account) external view override returns (uint256) {
        return _balances[account];
    }

    function allowance(address owner, address spender) external view override returns (uint256) {
        return _allowances[owner][spender];
    }

    // ──────────────────── ERC20 Mutations ────────────────────

    function approve(address spender, uint256 value) external override returns (bool) {
        _approve(_msgSender(), spender, value);
        return true;
    }

    function transfer(address to, uint256 amount) external override returns (bool) {
        _transferBondsFIFO(_msgSender(), to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        address spender = _msgSender();
        _spendAllowance(from, spender, amount);
        _transferBondsFIFO(from, to, amount);
        return true;
    }

    // ──────────────────── Bond-Specific ────────────────────

    /// @notice Transfer a specific bond by ID to a new owner.
    function transferBond(uint256 bondId, address to) external {
        Bond storage bond = bonds[bondId];
        if (bond.amount == 0) revert BondDoesNotExist();
        address from = bond.owner;
        if (from != _msgSender()) revert InsufficientBalance();
        if (to == address(0)) revert ZeroAddress();

        uint256 amount = bond.amount;
        _chargeFee(from);
        _moveBond(bondId, from, to);

        _balances[from] -= amount;
        _balances[to] += amount;

        emit Transfer(from, to, amount);
    }

    /// @notice Get all bond IDs owned by an address.
    function getUserBondIds(address user) external view returns (uint256[] memory) {
        return _userBondIds[user];
    }

    /// @notice Get full bond details.
    function getBond(uint256 bondId) external view returns (Bond memory) {
        return bonds[bondId];
    }

    /// @notice Get the count of bonds owned by a user.
    function getUserBondCount(address user) external view returns (uint256) {
        return _userBondIds[user].length;
    }

    // ──────────────────── Vault-Only ────────────────────

    /// @notice Mint a new bond. Only callable by vault.
    function mintBond(address owner, address depositor, uint256 amount, uint256 maturityTimestamp, address depositToken)
        external
        onlyVault
        returns (uint256 bondId)
    {
        bondId = nextBondId++;
        bonds[bondId] = Bond({
            id: bondId,
            depositor: depositor,
            owner: owner,
            amount: amount,
            maturityTimestamp: maturityTimestamp,
            depositToken: depositToken
        });
        _userBondIds[owner].push(bondId);
        _balances[owner] += amount;
        _totalSupply += amount;

        emit Transfer(address(0), owner, amount);
    }

    /// @notice Burn a bond. Only callable by vault.
    function burnBond(uint256 bondId) external onlyVault returns (Bond memory burned) {
        burned = bonds[bondId];
        if (burned.amount == 0) revert BondDoesNotExist();

        address owner = burned.owner;
        _balances[owner] -= burned.amount;
        _totalSupply -= burned.amount;

        _removeBondFromUser(owner, bondId);
        delete bonds[bondId];

        emit Transfer(owner, address(0), burned.amount);
    }

    /// @notice Set the TLBT transfer fee. Only callable by vault.
    function setTransferFee(uint256 _fee, address _feeRecipient) external onlyVault {
        transferFee = _fee;
        feeRecipient = _feeRecipient;
    }

    // ──────────────────── Internals ────────────────────

    function _approve(address owner, address spender, uint256 value) internal {
        _allowances[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    function _spendAllowance(address owner, address spender, uint256 value) internal {
        uint256 currentAllowance = _allowances[owner][spender];
        if (currentAllowance != type(uint256).max) {
            if (currentAllowance < value) revert InsufficientAllowance();
            unchecked {
                _allowances[owner][spender] = currentAllowance - value;
            }
        }
    }

    /// @dev Transfer bonds FIFO (earliest maturity first). Splits bonds if needed.
    function _transferBondsFIFO(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        if (_balances[from] < amount) revert InsufficientBalance();

        _chargeFee(from);

        // Sort user bonds by maturity (selection sort on small arrays — gas-acceptable for typical use)
        uint256[] storage bondIds = _userBondIds[from];
        uint256 len = bondIds.length;

        // Build sorted index by maturity (earliest first)
        uint256[] memory sorted = new uint256[](len);
        for (uint256 i = 0; i < len; i++) {
            sorted[i] = bondIds[i];
        }
        for (uint256 i = 0; i < len; i++) {
            for (uint256 j = i + 1; j < len; j++) {
                if (bonds[sorted[j]].maturityTimestamp < bonds[sorted[i]].maturityTimestamp) {
                    uint256 tmp = sorted[i];
                    sorted[i] = sorted[j];
                    sorted[j] = tmp;
                }
            }
        }

        uint256 remaining = amount;
        for (uint256 i = 0; i < len && remaining > 0; i++) {
            uint256 bondId = sorted[i];
            Bond storage bond = bonds[bondId];
            if (bond.amount == 0) continue;

            if (bond.amount <= remaining) {
                // Move entire bond
                remaining -= bond.amount;
                _moveBond(bondId, from, to);
            } else {
                // Split bond: reduce original, create new bond for recipient
                uint256 splitAmount = remaining;
                bond.amount -= splitAmount;
                remaining = 0;

                uint256 newBondId = nextBondId++;
                bonds[newBondId] = Bond({
                    id: newBondId,
                    depositor: bond.depositor,
                    owner: to,
                    amount: splitAmount,
                    maturityTimestamp: bond.maturityTimestamp,
                    depositToken: bond.depositToken
                });
                _userBondIds[to].push(newBondId);
            }
        }

        _balances[from] -= amount;
        _balances[to] += amount;

        emit Transfer(from, to, amount);
    }

    function _moveBond(uint256 bondId, address from, address to) internal {
        bonds[bondId].owner = to;
        _removeBondFromUser(from, bondId);
        _userBondIds[to].push(bondId);
    }

    function _removeBondFromUser(address user, uint256 bondId) internal {
        uint256[] storage ids = _userBondIds[user];
        uint256 len = ids.length;
        for (uint256 i = 0; i < len; i++) {
            if (ids[i] == bondId) {
                ids[i] = ids[len - 1];
                ids.pop();
                return;
            }
        }
    }

    function _chargeFee(address from) internal {
        if (transferFee > 0 && feeRecipient != address(0)) {
            // Fee is in TLBT tokens — vault must have granted TLBT burn/transfer capability
            // The fee is burned from the sender's TLBT balance and minted to fee recipient
            tlbt.burn(from, transferFee);
            tlbt.mint(feeRecipient, transferFee);
        }
    }
}
