// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title TLBT - Time-Lock Balance Token (Internal, Non-Tradable ERC20)
/// @author Calvin Kimani
/// @notice Represents 1:1 locked deposits. Only the vault and TLB contract can mint/burn.
///         External transfers are blocked.
contract TLBT is ERC20 {
    address public immutable vault;
    address public tlb;

    error OnlyAuthorized();
    error TransferDisabled();
    error AlreadySet();

    modifier onlyAuthorized() {
        if (msg.sender != vault && msg.sender != tlb) revert OnlyAuthorized();
        _;
    }

    constructor(address _vault) ERC20("Time-Lock Balance Token", "TLBT") {
        vault = _vault;
    }

    /// @notice Set the TLB contract address. Can only be called once by the vault.
    function setTLB(address _tlb) external {
        if (msg.sender != vault) revert OnlyAuthorized();
        if (tlb != address(0)) revert AlreadySet();
        tlb = _tlb;
    }

    function mint(address to, uint256 amount) external onlyAuthorized {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyAuthorized {
        _burn(from, amount);
    }

    /// @dev Override _update to block all transfers except mint/burn by authorized contracts.
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) {
            revert TransferDisabled();
        }
        super._update(from, to, value);
    }
}
