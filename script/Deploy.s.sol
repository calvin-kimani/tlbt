// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {TimeLockVault} from "../src/TimeLockVault.sol";
import {TLBT} from "../src/TLBT.sol";
import {TLB} from "../src/TLB.sol";

contract Deploy is Script {
    function run() external {
        address usdc = vm.envAddress("USDC_ADDRESS");
        address usdt = vm.envAddress("USDT_ADDRESS");
        address owner = vm.envAddress("OWNER_ADDRESS");

        vm.startBroadcast();

        // 1. Deploy vault implementation
        TimeLockVault vaultImpl = new TimeLockVault();

        // 2. Deploy proxy (don't initialize yet — need TLBT/TLB addresses)
        ERC1967Proxy proxy = new ERC1967Proxy(address(vaultImpl), "");
        address vaultProxy = address(proxy);

        // 3. Deploy TLBT and TLB pointing to the vault proxy
        TLBT tlbt = new TLBT(vaultProxy);
        TLB tlb = new TLB(vaultProxy, address(tlbt));

        // 4. Initialize vault through proxy
        TimeLockVault(vaultProxy).initialize(usdc, usdt, address(tlbt), address(tlb), owner);

        vm.stopBroadcast();

        console.log("Vault Proxy:", vaultProxy);
        console.log("Vault Impl:", address(vaultImpl));
        console.log("TLBT:", address(tlbt));
        console.log("TLB:", address(tlb));
    }
}
