// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Yanki} from "../src/Yanki.sol";

/// Kullanim:
///   forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
/// WINDOW_BLOCKS ortam degiskeni verilmezse 15 blok (~6 sn) kullanilir.
contract Deploy is Script {
    function run() external returns (Yanki yanki) {
        uint64 window = uint64(vm.envOr("WINDOW_BLOCKS", uint256(15)));
        vm.startBroadcast();
        yanki = new Yanki(window);
        vm.stopBroadcast();
        console.log("Yanki deployed at:", address(yanki));
        console.log("window (blocks):", window);
    }
}
