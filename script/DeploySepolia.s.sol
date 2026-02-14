// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {TimeLockVault} from "../src/TimeLockVault.sol";
import {TLBT} from "../src/TLBT.sol";
import {TLB} from "../src/TLB.sol";
import {MockERC20} from "../test/mocks/MockERC20.sol";

/// @notice Deploys the full TimeLock Vault protocol to Sepolia with mock stablecoins.
contract DeploySepolia is Script {
    function run() external {
        address owner = vm.envAddress("OWNER_ADDRESS");

        vm.startBroadcast();

        // 1. Deploy mock stablecoins
        MockERC20 usdc = new MockERC20("USD Coin", "USDC", 6);
        MockERC20 usdt = new MockERC20("Tether USD", "USDT", 6);

        // 2. Mint test tokens to owner (1,000,000 each)
        usdc.mint(owner, 1_000_000e6);
        usdt.mint(owner, 1_000_000e6);

        // 3. Deploy vault implementation
        TimeLockVault vaultImpl = new TimeLockVault();

        // 4. Deploy proxy (uninitialized)
        ERC1967Proxy proxy = new ERC1967Proxy(address(vaultImpl), "");
        address vaultProxy = address(proxy);

        // 5. Deploy TLBT and TLB pointing to vault proxy
        TLBT tlbt = new TLBT(vaultProxy);
        TLB tlb = new TLB(vaultProxy, address(tlbt));

        // 6. Initialize vault through proxy
        TimeLockVault(vaultProxy).initialize(
            address(usdc), address(usdt), address(tlbt), address(tlb), owner
        );

        vm.stopBroadcast();

        console.log("=== Sepolia Deployment ===");
        console.log("USDC:", address(usdc));
        console.log("USDT:", address(usdt));
        console.log("Vault Proxy:", vaultProxy);
        console.log("Vault Impl:", address(vaultImpl));
        console.log("TLBT:", address(tlbt));
        console.log("TLB:", address(tlb));
        console.log("Owner:", owner);
    }
}
