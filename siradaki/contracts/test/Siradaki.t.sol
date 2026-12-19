// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Siradaki} from "../src/Siradaki.sol";
import {TestTRY} from "../src/TestTRY.sol";

abstract contract SiradakiBase is Test {
    Siradaki s;
    TestTRY tl;

    address registrar = makeAddr("registrar");
    address organizer = makeAddr("organizer");
    address gate = makeAddr("gate");
    address ali = makeAddr("ali");
    address banu = makeAddr("banu");
    address can = makeAddr("can");
    address deniz = makeAddr("deniz");
    address ece = makeAddr("ece");
    address yabanci = makeAddr("yabanci"); // onaysiz

    uint64 constant WINDOW = 30;
    uint128 constant PRICE = 150_000; // 1.500,00
    uint256 constant START = 500_000;
    uint32 constant GATE_ID = 1;
    bytes8 constant CODE = 0xa1b2c3d4e5f60718;
    uint256 ev;

    function setUp() public virtual {
        vm.roll(100);
        s = new Siradaki(registrar, WINDOW);
        tl = s.tTRY();
        address[6] memory people = [organizer, ali, banu, can, deniz, ece];
        for (uint256 i = 0; i < people.length; i++) _onboard(people[i]);
        // Demo kurulumu: kapasite 4, davetiye kotasi 1 => halka acik 3 bilet
        vm.prank(organizer);
        ev = s.createEvent(4, 1, PRICE);
        vm.prank(organizer);
        s.setGate(ev, gate, true);
    }

    function _onboard(address user) internal {
        vm.prank(registrar);
        s.onboard(user);
        vm.prank(user);
        tl.approve(address(s), type(uint256).max);
    }

    function _buy(address user) internal returns (uint256) {
        vm.prank(user);
        return s.buy(ev);
    }

    /// ali, banu, can halka acik 3 bileti alir.
    function _sellOut() internal returns (uint256 a, uint256 b, uint256 c) {
        return (_buy(ali), _buy(banu), _buy(can));
    }

    function _join(address user) internal {
        vm.prank(user);
        s.joinQueue(ev);
    }

    function _return(address user, uint256 id) internal {
        vm.prank(user);
        s.returnTicket(id);
    }

    function _openDoors() internal {
        vm.prank(organizer);
        s.openDoors(ev);
    }

    function _end() internal {
        vm.prank(organizer);
        s.endEvent(ev);
    }

    function _hash(uint256 eventId, uint32 gateId, uint64 slot, bytes8 code) internal pure returns (bytes32) {
        return keccak256(abi.encode(eventId, gateId, slot, code));
    }

    function _challenge(uint64 slot) internal {
        vm.prank(gate);
        s.setChallenge(ev, GATE_ID, slot, _hash(ev, GATE_ID, slot, CODE));
    }

    function _flags(uint256 id) internal view returns (bool used, bool inPool) {
        (,, used, inPool) = s.tickets(id);
    }
}

contract SiradakiTest is SiradakiBase {
    // ================================================================ kayit ve test parasi
    function test_Onboard_ApprovesMintsAndForwardsMon() public {
        vm.deal(registrar, 1 ether);
        vm.expectEmit(address(s));
        emit Siradaki.Onboarded(yabanci);
        vm.prank(registrar);
        s.onboard{value: 0.2 ether}(yabanci);
        assertTrue(s.approved(yabanci));
        assertEq(tl.balanceOf(yabanci), START);
        assertEq(yabanci.balance, 0.2 ether);
        assertEq(address(s).balance, 0);
    }

    function test_Onboard_Reverts() public {
        vm.prank(ali);
        vm.expectRevert(Siradaki.NotRegistrar.selector);
        s.onboard(yabanci);
        vm.startPrank(registrar);
        vm.expectRevert(Siradaki.AlreadyApproved.selector);
        s.onboard(ali);
        vm.expectRevert(Siradaki.InvalidParams.selector);
        s.onboard(address(0));
        vm.stopPrank();
    }

    function test_TestTRY_OnlyContractMints() public {
        assertEq(tl.decimals(), 2);
        assertEq(tl.name(), unicode"Test TL (değersiz)");
        address[3] memory callers = [registrar, organizer, address(this)];
        for (uint256 i = 0; i < callers.length; i++) {
            vm.prank(callers[i]);
            vm.expectRevert(TestTRY.NotMinter.selector);
            tl.mint(ali, 1);
        }
    }

    function test_Registrar_CannotBuyOrCreate() public {
        vm.startPrank(registrar);
        vm.expectRevert(Siradaki.NotApproved.selector);
        s.buy(ev);
        vm.expectRevert(Siradaki.NotApproved.selector);
        s.createEvent(4, 1, PRICE);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.invite(ev, ali);
        vm.stopPrank();
    }

    function test_Constructor_InvalidParams() public {
        vm.expectRevert(Siradaki.InvalidParams.selector);
        new Siradaki(address(0), WINDOW);
        vm.expectRevert(Siradaki.InvalidParams.selector);
        new Siradaki(registrar, 0);
    }

    // ================================================================ etkinlik
    function test_CreateEvent_InvalidParams() public {
        vm.startPrank(organizer);
        vm.expectRevert(Siradaki.InvalidParams.selector);
        s.createEvent(0, 0, PRICE);
        vm.expectRevert(Siradaki.InvalidParams.selector);
        s.createEvent(4, 5, PRICE);
        vm.expectRevert(Siradaki.InvalidParams.selector);
        s.createEvent(4, 1, 0);
        vm.stopPrank();
    }

    function test_Organizer_OnlyOwnEvent() public {
        vm.startPrank(ali);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.setGate(ev, ali, true);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.invite(ev, banu);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.openDoors(ev);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.endEvent(ev);
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.withdraw(ev);
        vm.stopPrank();
    }

    function test_Phases_OnlyForward() public {
        vm.startPrank(organizer);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.endEvent(ev);
        s.openDoors(ev);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.openDoors(ev);
        s.endEvent(ev);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.openDoors(ev);
        vm.stopPrank();
    }

    // ================================================================ aktarim yasagi (T1)
    function test_Transfer_Reverts() public {
        uint256 id = _buy(ali);
        vm.startPrank(ali);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.transferFrom(ali, banu, id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.safeTransferFrom(ali, banu, id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.safeTransferFrom(ali, banu, id, "");
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.approve(banu, id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.setApprovalForAll(banu, true);
        vm.stopPrank();
        assertEq(s.ownerOf(id), ali);
    }

    // ================================================================ satin alma
    function test_Buy_PaysExactPrice() public {
        uint256 id = _buy(ali);
        assertEq(id, 1);
        assertEq(s.ownerOf(id), ali);
        assertEq(s.ticketOf(ev, ali), id);
        assertEq(tl.balanceOf(ali), START - PRICE);
        assertEq(tl.balanceOf(address(s)), PRICE);
    }

    function test_Buy_SoldOut() public {
        _sellOut(); // 4 - 1 kota = 3
        vm.prank(deniz);
        vm.expectRevert(Siradaki.SoldOut.selector);
        s.buy(ev);
    }

    function test_Buy_OnePerPerson() public {
        _buy(ali);
        vm.prank(ali);
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.buy(ev);
    }

    function test_Buy_NotApproved() public {
        vm.prank(yabanci);
        vm.expectRevert(Siradaki.NotApproved.selector);
        s.buy(ev);
    }

    function test_Buy_WrongPhase() public {
        vm.prank(ali);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.buy(999);
        _openDoors();
        vm.prank(ali);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.buy(ev);
    }

    function test_Buy_WithoutPaymentRevertsEverything() public {
        vm.prank(ali);
        tl.approve(address(s), 0);
        vm.prank(ali);
        vm.expectRevert();
        s.buy(ev);
        assertEq(s.ticketOf(ev, ali), 0);
        (,,, uint32 publicMinted,,,,) = s.events(ev);
        assertEq(publicMinted, 0);
    }

    // ================================================================ sira
    function test_Join_OnlyAfterSoldOut() public {
        _buy(ali);
        vm.prank(deniz);
        vm.expectRevert(Siradaki.NotSoldOut.selector);
        s.joinQueue(ev);
        _buy(banu);
        _buy(can);
        _join(deniz);
        assertTrue(s.inQueue(ev, deniz));
        assertEq(tl.balanceOf(deniz), START - PRICE);
    }

    function test_Join_Reverts() public {
        _sellOut();
        vm.prank(ali);
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.joinQueue(ev);
        vm.prank(yabanci);
        vm.expectRevert(Siradaki.NotApproved.selector);
        s.joinQueue(ev);
        _join(deniz);
        vm.prank(deniz);
        vm.expectRevert(Siradaki.AlreadyInQueue.selector);
        s.joinQueue(ev);
        _openDoors();
        vm.prank(ece);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.joinQueue(ev);
    }

    function test_LeaveQueue_Refunds_AfterDoorsOpen() public {
        _sellOut();
        _join(deniz);
        _join(ece);
        _openDoors();
        vm.prank(deniz);
        s.leaveQueue(ev);
        assertEq(tl.balanceOf(deniz), START);
        _end();
        vm.prank(organizer);
        s.withdraw(ev); // organizator cektikten sonra bile siradakinin parasi durur
        vm.prank(ece);
        s.leaveQueue(ev);
        assertEq(tl.balanceOf(ece), START);
        assertEq(tl.balanceOf(address(s)), 0);
    }

    function test_LeaveQueue_FromMiddle_KeepsOrder() public {
        (uint256 a, uint256 b,) = _sellOut();
        _join(deniz);
        _join(ece);
        _join(organizer);
        vm.prank(ece);
        s.leaveQueue(ev);
        address[] memory q = s.queueOf(ev);
        assertEq(q.length, 2);
        assertEq(q[0], deniz);
        assertEq(q[1], organizer);
        _return(ali, a);
        _return(banu, b);
        assertEq(s.ownerOf(a), deniz);
        assertEq(s.ownerOf(b), organizer);
    }

    function test_LeaveQueue_EndsAndRejoinGoesToBack() public {
        _sellOut();
        _join(deniz);
        _join(ece);
        vm.prank(deniz);
        s.leaveQueue(ev); // bastan
        _join(deniz);
        address[] memory q = s.queueOf(ev);
        assertEq(q[0], ece);
        assertEq(q[1], deniz);
        vm.prank(deniz);
        s.leaveQueue(ev); // sondan
        vm.prank(ece);
        s.leaveQueue(ev); // tek kalan
        assertEq(s.queueOf(ev).length, 0);
        vm.prank(ece);
        vm.expectRevert(Siradaki.NotInQueue.selector);
        s.leaveQueue(ev);
    }

    // ================================================================ iade ve takas
    function test_Return_SwapsWithFirstInQueue() public {
        (uint256 a,,) = _sellOut();
        _join(deniz);
        _join(ece);
        vm.expectEmit(address(s));
        emit Siradaki.Swapped(ev, a, ali, deniz, PRICE);
        _return(ali, a);
        assertEq(s.ownerOf(a), deniz);
        assertEq(s.ticketOf(ev, deniz), a);
        assertEq(s.ticketOf(ev, ali), 0);
        assertFalse(s.inQueue(ev, deniz));
        assertTrue(s.inQueue(ev, ece));
    }

    function test_Return_SellerGetsExactPrice() public {
        (uint256 a,,) = _sellOut();
        _join(deniz);
        uint256 vault = tl.balanceOf(address(s));
        _return(ali, a);
        assertEq(tl.balanceOf(ali), START);
        assertEq(tl.balanceOf(deniz), START - PRICE);
        assertEq(tl.balanceOf(address(s)), vault - PRICE);
    }

    function test_Return_EmptyQueue_ThenJoin_Swaps() public {
        (uint256 a, uint256 b,) = _sellOut();
        _return(ali, a);
        _return(banu, b);
        assertEq(s.ownerOf(a), ali); // alici cikana kadar sahibinde
        assertEq(tl.balanceOf(ali), START - PRICE);
        _join(deniz);
        assertEq(s.ownerOf(a), deniz); // ilk birakilan ilk satilir
        assertEq(tl.balanceOf(ali), START);
        assertEq(tl.balanceOf(deniz), START - PRICE);
        (, bool inPool) = _flags(a);
        assertFalse(inPool);
        uint256[] memory pool = s.poolOf(ev);
        assertEq(pool.length, 1);
        assertEq(pool[0], b);
    }

    function test_Return_SellerCanQueueAgain() public {
        (uint256 a,,) = _sellOut();
        _join(deniz);
        _return(ali, a);
        _join(ali);
        _return(deniz, a);
        assertEq(s.ownerOf(a), ali);
        assertEq(tl.balanceOf(deniz), START);
    }

    function test_Return_Reverts() public {
        (uint256 a,,) = _sellOut();
        vm.prank(banu);
        vm.expectRevert(Siradaki.NotOwner.selector);
        s.returnTicket(a);
        _return(ali, a);
        vm.prank(ali);
        vm.expectRevert(Siradaki.AlreadyInPool.selector);
        s.returnTicket(a);
        vm.prank(ali); // havuzda bileti varken siraya giremez
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.joinQueue(ev);
        _openDoors();
        vm.prank(ali);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.returnTicket(a);
    }

    function test_CancelReturn() public {
        (uint256 a,,) = _sellOut();
        vm.prank(ali);
        vm.expectRevert(Siradaki.NotInPool.selector);
        s.cancelReturn(a);
        _return(ali, a);
        vm.prank(banu);
        vm.expectRevert(Siradaki.NotOwner.selector);
        s.cancelReturn(a);
        vm.prank(ali);
        s.cancelReturn(a);
        assertEq(s.poolOf(ev).length, 0);
        _join(deniz);
        assertEq(s.ownerOf(a), ali);
        assertTrue(s.inQueue(ev, deniz));
    }

    // ================================================================ davetiye
    function test_Invite_Quota() public {
        vm.startPrank(organizer);
        uint256 id = s.invite(ev, deniz);
        vm.expectRevert(Siradaki.QuotaFull.selector);
        s.invite(ev, ece);
        vm.stopPrank();
        assertEq(s.ownerOf(id), deniz);
        assertEq(tl.balanceOf(deniz), START);
        _sellOut(); // davetiye halka acik kontenjani yemez
    }

    function test_Invite_NotReturnable() public {
        vm.prank(organizer);
        uint256 id = s.invite(ev, deniz);
        vm.prank(deniz);
        vm.expectRevert(Siradaki.InviteNotReturnable.selector);
        s.returnTicket(id);
    }

    function test_Invite_Reverts() public {
        _sellOut();
        _join(deniz);
        vm.startPrank(organizer);
        vm.expectRevert(Siradaki.NotApproved.selector);
        s.invite(ev, yabanci);
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.invite(ev, ali);
        vm.expectRevert(Siradaki.AlreadyInQueue.selector);
        s.invite(ev, deniz);
        s.openDoors(ev);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.invite(ev, ece);
        vm.stopPrank();
    }

    // ================================================================ kapi
    function test_SetChallenge_Reverts() public {
        vm.prank(gate);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.setChallenge(ev, GATE_ID, 1, bytes32(uint256(1)));
        _openDoors();
        vm.prank(ali);
        vm.expectRevert(Siradaki.NotGate.selector);
        s.setChallenge(ev, GATE_ID, 1, bytes32(uint256(1)));
        _challenge(1);
        vm.prank(gate);
        vm.expectRevert(Siradaki.SlotTaken.selector);
        s.setChallenge(ev, GATE_ID, 1, bytes32(uint256(1)));
        vm.prank(organizer);
        s.setGate(ev, gate, false);
        vm.prank(gate);
        vm.expectRevert(Siradaki.NotGate.selector);
        s.setChallenge(ev, GATE_ID, 2, bytes32(uint256(1)));
    }

    function test_Redeem_Valid() public {
        uint256 id = _buy(ali);
        _openDoors();
        _challenge(42);
        vm.roll(block.number + WINDOW); // pencerenin son blogu
        vm.expectEmit(address(s));
        emit Siradaki.TicketRedeemed(ev, id, ali, GATE_ID, 42);
        vm.prank(ali);
        s.redeem(id, GATE_ID, 42, CODE);
        (bool used,) = _flags(id);
        assertTrue(used);
    }

    function test_Redeem_WrongCode() public {
        uint256 id = _buy(ali);
        _openDoors();
        _challenge(1);
        vm.startPrank(ali);
        vm.expectRevert(Siradaki.BadCode.selector);
        s.redeem(id, GATE_ID, 1, bytes8(uint64(1)));
        vm.expectRevert(Siradaki.BadCode.selector); // yazilmamis slot
        s.redeem(id, GATE_ID, 2, CODE);
        vm.expectRevert(Siradaki.BadCode.selector); // baska kapi
        s.redeem(id, GATE_ID + 1, 1, CODE);
        vm.stopPrank();
    }

    function test_Redeem_StaleCode() public {
        uint256 id = _buy(ali);
        _openDoors();
        _challenge(1);
        vm.roll(block.number + WINDOW + 1);
        vm.prank(ali);
        vm.expectRevert(Siradaki.StaleCode.selector);
        s.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_Twice() public {
        uint256 id = _buy(ali);
        _openDoors();
        _challenge(1);
        _challenge(2);
        vm.startPrank(ali);
        s.redeem(id, GATE_ID, 1, CODE);
        vm.expectRevert(Siradaki.AlreadyUsed.selector);
        s.redeem(id, GATE_ID, 2, CODE);
        vm.expectRevert(Siradaki.AlreadyUsed.selector); // kullanilmis bilet iade edilemez
        s.returnTicket(id);
        vm.stopPrank();
    }

    function test_Redeem_NotOwner() public {
        (uint256 a,,) = _sellOut();
        _join(deniz);
        _return(ali, a);
        _openDoors();
        _challenge(1);
        vm.prank(ali); // eski sahibi giremez
        vm.expectRevert(Siradaki.NotOwner.selector);
        s.redeem(a, GATE_ID, 1, CODE);
        vm.prank(deniz);
        s.redeem(a, GATE_ID, 1, CODE);
    }

    function test_Redeem_WrongPhase() public {
        uint256 id = _buy(ali);
        vm.prank(ali);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.redeem(id, GATE_ID, 1, CODE);
        _openDoors();
        _challenge(1);
        _end();
        vm.prank(ali);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.redeem(id, GATE_ID, 1, CODE);
    }

    function test_PoolTicket_CanEnterAfterDoors() public {
        (uint256 a,,) = _sellOut();
        _return(ali, a);
        _openDoors();
        _challenge(1);
        vm.prank(ali);
        s.redeem(a, GATE_ID, 1, CODE);
        (bool used, bool inPool) = _flags(a);
        assertTrue(used);
        assertFalse(inPool);
        assertEq(s.poolOf(ev).length, 0);
    }

    function testFuzz_Redeem_WrongCodeAlwaysReverts(bytes8 guess) public {
        vm.assume(guess != CODE);
        uint256 id = _buy(ali);
        _openDoors();
        _challenge(1);
        vm.prank(ali);
        vm.expectRevert(Siradaki.BadCode.selector);
        s.redeem(id, GATE_ID, 1, guess);
    }

    // ================================================================ gelir
    function test_Withdraw_OnlyOnce_AfterEnd() public {
        (uint256 a,,) = _sellOut();
        _join(deniz);
        _return(ali, a); // takas geliri degistirmez
        vm.startPrank(organizer);
        s.invite(ev, ece); // davetiye gelir yazmaz
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.withdraw(ev);
        s.openDoors(ev);
        vm.expectRevert(Siradaki.WrongPhase.selector);
        s.withdraw(ev);
        s.endEvent(ev);
        s.withdraw(ev);
        assertEq(tl.balanceOf(organizer), START + 3 * uint256(PRICE));
        assertEq(tl.balanceOf(address(s)), 0);
        vm.expectRevert(Siradaki.AlreadyWithdrawn.selector);
        s.withdraw(ev);
        vm.stopPrank();
    }
}
