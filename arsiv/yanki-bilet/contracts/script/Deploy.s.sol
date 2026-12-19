// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {YankiTicket} from "../src/YankiTicket.sol";

/// Kullanim (Monad testnet; degerleri docs.monad.xyz'den dogrulayin):
///   forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $DEPLOYER_KEY --broadcast
/// Ortam degiskenleri (opsiyonel, verilmezse deploy eden adres kullanilir):
///   MINTER_ADDRESS     backend relayer cuzdani
///   ORGANIZER_ADDRESS  demo organizator cuzdani
contract Deploy is Script {
    function run() external returns (YankiTicket t) {
        vm.startBroadcast();
        address deployer = msg.sender;
        address minter = vm.envOr("MINTER_ADDRESS", deployer);
        address organizer = vm.envOr("ORGANIZER_ADDRESS", deployer);
        t = new YankiTicket(deployer, minter);
        t.grantRole(t.ORGANIZER_ROLE(), organizer);
        vm.stopBroadcast();
        console.log("YankiTicket:", address(t));
        console.log("admin:", deployer);
        console.log("minter:", minter);
        console.log("organizer:", organizer);
    }
}
