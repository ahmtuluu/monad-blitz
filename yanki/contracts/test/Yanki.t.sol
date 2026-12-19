// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Yanki} from "../src/Yanki.sol";

contract YankiTest is Test {
    Yanki yanki;

    uint64 constant WINDOW = 15; // ~6 sn (400ms blok)
    address beacon = makeAddr("beacon");
    address ali = makeAddr("ali"); // sinifta
    address veli = makeAddr("veli"); // evde, hile deniyor
    bytes code = hex"a1b2c3d4e5f6";
    uint256 roomId;

    function setUp() public {
        vm.roll(100);
        yanki = new Yanki(WINDOW);
        vm.prank(beacon);
        roomId = yanki.createRoom("CS101");
    }

    // ---------------------------------------------------------------- yardimcilar

    function _setCode(uint64 slot, bytes memory c) internal {
        bytes32 h = yanki.codeHashOf(roomId, slot, c); // prank'tan ONCE hesapla
        vm.prank(beacon);
        yanki.setCode(roomId, slot, h);
    }

    function _checkIn(address who, uint64 slot, bytes memory heardCode) internal {
        bytes32 commitment = yanki.commitmentOf(roomId, slot, heardCode, who);
        vm.prank(who);
        yanki.checkIn(roomId, slot, commitment);
    }

    function _reveal(uint64 slot, bytes memory c) internal {
        vm.roll(block.number + WINDOW + 1);
        vm.prank(beacon);
        yanki.revealCode(roomId, slot, c);
    }

    // ---------------------------------------------------------------- oda

    function test_CreateRoom() public view {
        (address b, uint64 lastSlot, uint32 count, string memory name) = yanki.rooms(roomId);
        assertEq(b, beacon);
        assertEq(lastSlot, 0);
        assertEq(count, 0);
        assertEq(name, "CS101");
        assertEq(yanki.roomCount(), 1);
    }

    function test_OnlyBeaconCanSetCode() public {
        bytes32 h = yanki.codeHashOf(roomId, 1, code);
        vm.prank(ali);
        vm.expectRevert(Yanki.NotBeacon.selector);
        yanki.setCode(roomId, 1, h);
    }

    function test_SetCodeUnknownRoomReverts() public {
        vm.prank(beacon);
        vm.expectRevert(Yanki.UnknownRoom.selector);
        yanki.setCode(999, 1, bytes32(uint256(1)));
    }

    function test_SlotMustIncrease() public {
        _setCode(5, code);
        vm.prank(beacon);
        vm.expectRevert(Yanki.SlotNotIncreasing.selector);
        yanki.setCode(roomId, 5, bytes32(uint256(1)));
        vm.prank(beacon);
        vm.expectRevert(Yanki.SlotNotIncreasing.selector);
        yanki.setCode(roomId, 4, bytes32(uint256(1)));
    }

    function test_EmptyHashReverts() public {
        vm.prank(beacon);
        vm.expectRevert(Yanki.EmptyHash.selector);
        yanki.setCode(roomId, 1, bytes32(0));
    }

    // ---------------------------------------------------------------- mutlu yol

    function test_HappyPath() public {
        _setCode(1, code);
        vm.roll(block.number + 3); // ses iletimi + onay gecikmesi
        _checkIn(ali, 1, code);
        assertFalse(yanki.isPresent(roomId, ali), "kod aciklanmadan kesinlesmemeli");

        _reveal(1, code);
        assertTrue(yanki.isPresent(roomId, ali));

        yanki.confirm(roomId, ali);
        assertTrue(yanki.attended(roomId, ali));
        (,, uint32 count,) = yanki.rooms(roomId);
        assertEq(count, 1);
    }

    function test_CheckInOnLastBlockOfWindow() public {
        _setCode(1, code);
        vm.roll(block.number + WINDOW);
        _checkIn(ali, 1, code);
        _reveal(1, code);
        assertTrue(yanki.isPresent(roomId, ali));
    }

    // ---------------------------------------------------------------- hile senaryolari

    /// Kodu gec ileten (ornegin evden kayit dinleyen) kisi pencereyi kacirir.
    function test_LateCheckInReverts() public {
        _setCode(1, code);
        vm.roll(block.number + WINDOW + 1);
        bytes32 commitment = yanki.commitmentOf(roomId, 1, code, veli);
        vm.prank(veli);
        vm.expectRevert(Yanki.WindowClosed.selector);
        yanki.checkIn(roomId, 1, commitment);
    }

    /// Veli, Ali'nin zincirdeki taahhudunu kopyalar: adres baglantili oldugu icin ise yaramaz.
    function test_CopiedCommitmentFails() public {
        _setCode(1, code);
        bytes32 alisCommitment = yanki.commitmentOf(roomId, 1, code, ali);
        vm.prank(ali);
        yanki.checkIn(roomId, 1, alisCommitment);
        vm.prank(veli);
        yanki.checkIn(roomId, 1, alisCommitment);

        _reveal(1, code);
        assertTrue(yanki.isPresent(roomId, ali));
        assertFalse(yanki.isPresent(roomId, veli));
        vm.expectRevert(Yanki.NotPresent.selector);
        yanki.confirm(roomId, veli);
    }

    /// Kod aciklandiginda pencere coktan kapanmistir: aciklanan kodla gec katilim olmaz.
    function test_RevealedCodeCannotBeReused() public {
        _setCode(1, code);
        _reveal(1, code);
        bytes32 commitment = yanki.commitmentOf(roomId, 1, code, veli);
        vm.prank(veli);
        vm.expectRevert(Yanki.WindowClosed.selector);
        yanki.checkIn(roomId, 1, commitment);
    }

    /// Baska bir slotun koduyla katilim gecersizdir.
    function test_CodeFromOtherSlotFails() public {
        bytes memory code2 = hex"0102030405";
        _setCode(1, code);
        _setCode(2, code2);
        _checkIn(veli, 2, code); // slot 2'ye slot 1'in kodunu yolluyor
        _reveal(2, code2);
        assertFalse(yanki.isPresent(roomId, veli));
    }

    function test_WrongCodeFails() public {
        _setCode(1, code);
        _checkIn(veli, 1, hex"deadbeef");
        _reveal(1, code);
        assertFalse(yanki.isPresent(roomId, veli));
    }

    /// Yanlis cozulen kod, pencere icinde dogrusuyla duzeltilebilir.
    function test_RecheckInOverwrites() public {
        _setCode(1, code);
        _checkIn(ali, 1, hex"00");
        _checkIn(ali, 1, code);
        _reveal(1, code);
        assertTrue(yanki.isPresent(roomId, ali));
    }

    function test_CheckInUnknownSlotReverts() public {
        vm.prank(ali);
        vm.expectRevert(Yanki.UnknownSlot.selector);
        yanki.checkIn(roomId, 42, bytes32(uint256(1)));
    }

    function test_CheckInUnknownRoomReverts() public {
        vm.prank(ali);
        vm.expectRevert(Yanki.UnknownRoom.selector);
        yanki.checkIn(999, 1, bytes32(uint256(1)));
    }

    // ---------------------------------------------------------------- reveal kurallari

    function test_RevealBeforeWindowEndsReverts() public {
        _setCode(1, code);
        vm.roll(block.number + WINDOW);
        vm.prank(beacon);
        vm.expectRevert(Yanki.WindowStillOpen.selector);
        yanki.revealCode(roomId, 1, code);
    }

    function test_RevealWrongCodeReverts() public {
        _setCode(1, code);
        vm.roll(block.number + WINDOW + 1);
        vm.prank(beacon);
        vm.expectRevert(Yanki.WrongCode.selector);
        yanki.revealCode(roomId, 1, hex"01");
    }

    function test_RevealTwiceReverts() public {
        _setCode(1, code);
        _reveal(1, code);
        vm.prank(beacon);
        vm.expectRevert(Yanki.AlreadyRevealed.selector);
        yanki.revealCode(roomId, 1, code);
    }

    function test_OnlyBeaconCanReveal() public {
        _setCode(1, code);
        vm.roll(block.number + WINDOW + 1);
        vm.prank(veli);
        vm.expectRevert(Yanki.NotBeacon.selector);
        yanki.revealCode(roomId, 1, code);
    }

    // ---------------------------------------------------------------- confirm

    function test_ConfirmTwiceReverts() public {
        _setCode(1, code);
        _checkIn(ali, 1, code);
        _reveal(1, code);
        yanki.confirm(roomId, ali);
        vm.expectRevert(Yanki.AlreadyAttended.selector);
        yanki.confirm(roomId, ali);
    }

    function test_ManyAttendees() public {
        _setCode(1, code);
        for (uint256 i = 0; i < 30; i++) {
            _checkIn(address(uint160(1000 + i)), 1, code);
        }
        _reveal(1, code);
        for (uint256 i = 0; i < 30; i++) {
            yanki.confirm(roomId, address(uint160(1000 + i)));
        }
        (,, uint32 count,) = yanki.rooms(roomId);
        assertEq(count, 30);
    }

    // ---------------------------------------------------------------- fuzz

    function testFuzz_OnlyRightCodeAndSenderPass(bytes calldata realCode, bytes calldata guess, address who) public {
        vm.assume(realCode.length > 0 && who != address(0));
        _setCode(1, realCode);
        bytes32 commitment = yanki.commitmentOf(roomId, 1, guess, who);
        vm.prank(who);
        yanki.checkIn(roomId, 1, commitment);
        _reveal(1, realCode);
        assertEq(yanki.isPresent(roomId, who), keccak256(guess) == keccak256(realCode));
    }

    // ---------------------------------------------------------------- gas (forge test --gas-report)

    function test_GasCheckIn() public {
        _setCode(1, code);
        bytes32 commitment = yanki.commitmentOf(roomId, 1, code, ali);
        vm.prank(ali);
        uint256 g = gasleft();
        yanki.checkIn(roomId, 1, commitment);
        emit log_named_uint("checkIn gas", g - gasleft());
    }
}
