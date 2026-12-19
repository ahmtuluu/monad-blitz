// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Siradaki, IKayitMasasi} from "../src/Siradaki.sol";
import {KayitMasasi} from "../src/KayitMasasi.sol";
import {TestTRY} from "../src/TestTRY.sol";

abstract contract SiradakiBase is Test {
    Siradaki s;
    KayitMasasi masa;
    TestTRY tl;

    address owner = makeAddr("owner");
    address server = makeAddr("server");
    address org = makeAddr("organizer");
    address gate;
    uint256 gateKey;

    address[] users;
    uint128 constant PRICE = 150_000; // 1.500,00 tTRY
    uint256 constant MONEY_DROP = 1_000_000; // 10.000,00 tTRY
    uint256 constant GAS_DROP = 0.15 ether;
    uint256 ev;
    uint64 doorsBy;

    function setUp() public virtual {
        vm.warp(1_000_000);
        vm.roll(1_000);
        (gate, gateKey) = makeAddrAndKey("gate");
        vm.startPrank(owner);
        tl = new TestTRY(owner);
        masa = new KayitMasasi(owner, tl, GAS_DROP, MONEY_DROP);
        s = new Siradaki(owner, tl, IKayitMasasi(address(masa)));
        tl.setSiradaki(address(s));
        tl.setMinter(address(masa), true);
        masa.setOperator(server, true);
        s.setOrganizer(org, true);
        vm.stopPrank();
        vm.deal(address(masa), 100 ether);

        for (uint256 i = 0; i < 12; i++) users.push(makeAddr(string(abi.encodePacked("u", vm.toString(i)))));
        vm.prank(server);
        masa.registerBatch(users);

        doorsBy = uint64(block.timestamp + 1 days);
        vm.prank(org);
        ev = s.createEvent("Kulup konseri", 4, 1, PRICE, doorsBy); // 3 halka acik + 1 davetiye
    }

    // ---------------------------------------------------------------- yardimcilar
    function u(uint256 i) internal view returns (address) {
        return users[i];
    }

    function _buy(uint256 i) internal returns (uint256 id) {
        vm.prank(u(i));
        id = s.buy(ev);
    }

    function _join(uint256 i) internal {
        vm.prank(u(i));
        s.joinQueue(ev);
    }

    function _return(uint256 i, uint256 id) internal {
        vm.prank(u(i));
        s.returnTicket(id);
    }

    function _ev() internal view returns (Siradaki.Event memory) {
        return s.getEvent(ev);
    }

    /// Kura blogunu gecip blockhash'i ayarlar (forge varsayilan olarak blockhash vermez).
    function _passDraw() internal {
        uint64 db = _ev().drawBlock;
        require(db != 0, "kura kurulu degil");
        vm.roll(db + 1);
        vm.setBlockhash(db, keccak256(abi.encode("seed", db)));
    }

    function _gateSig(uint256 eventId, uint64 signedBlock) internal view returns (bytes memory) {
        bytes32 d = s.gateDigest(eventId, signedBlock);
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", d));
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(gateKey, h);
        return abi.encodePacked(r, ss, v);
    }

    /// Kasa denkligi: kontrattaki tTRY = cekilmemis gelir + siradakilerin kilitli parasi
    function _assertVault() internal view {
        Siradaki.Event memory e = _ev();
        assertEq(tl.balanceOf(address(s)), uint256(e.revenue) + uint256(e.price) * s.queueLength(ev), "kasa denkligi");
    }
}
