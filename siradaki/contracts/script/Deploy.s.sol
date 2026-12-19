// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Siradaki} from "../src/Siradaki.sol";

/// REGISTRAR_ADDRESS zorunlu (sunucu cuzdaninin adresi), WINDOW_BLOCKS istege bagli (varsayilan 30).
contract Deploy is Script {
    function run() external returns (Siradaki s) {
        address registrar = vm.envAddress("REGISTRAR_ADDRESS");
        uint64 window = uint64(vm.envOr("WINDOW_BLOCKS", uint256(30)));
        vm.startBroadcast();
        s = new Siradaki(registrar, window);
        vm.stopBroadcast();
        console.log("CONTRACT_ADDRESS=", address(s));
        console.log("TOKEN_ADDRESS=", address(s.tTRY()));
    }
}
