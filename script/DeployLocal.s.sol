// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {TimeLockVault} from "../src/TimeLockVault.sol";
import {TLBT} from "../src/TLBT.sol";
import {TLB} from "../src/TLB.sol";
import {MockERC20} from "../test/mocks/MockERC20.sol";

contract DeployLocal is Script {
    function run() external {
        // Anvil default account #0
        address deployer = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;

        vm.startBroadcast();

        // 1. Deploy mock stablecoins
        MockERC20 usdc = new MockERC20("USD Coin", "USDC", 6);
        MockERC20 usdt = new MockERC20("Tether USD", "USDT", 6);

        // 2. Mint test tokens to deployer (100,000 each)
        usdc.mint(deployer, 100_000e6);
        usdt.mint(deployer, 100_000e6);

        // 3. Deploy vault implementation
        TimeLockVault vaultImpl = new TimeLockVault();

        // 4. Deploy proxy
        ERC1967Proxy proxy = new ERC1967Proxy(address(vaultImpl), "");
        address vaultProxy = address(proxy);

        // 5. Deploy TLBT and TLB
        TLBT tlbt = new TLBT(vaultProxy);
        TLB tlb = new TLB(vaultProxy, address(tlbt));

        // 6. Initialize vault
        TimeLockVault(vaultProxy).initialize(
            address(usdc),
            address(usdt),
            address(tlbt),
            address(tlb),
            deployer
        );

        vm.stopBroadcast();

        console.log("=== Local Deployment ===");
        console.log("USDC:", address(usdc));
        console.log("USDT:", address(usdt));
        console.log("Vault Proxy:", vaultProxy);
        console.log("TLBT:", address(tlbt));
        console.log("TLB:", address(tlb));
        console.log("Deployer:", deployer);
        console.log("USDC balance:", usdc.balanceOf(deployer));
        console.log("USDT balance:", usdt.balanceOf(deployer));
    }
}
