// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SiradakiBase} from "./Base.t.sol";
import {Siradaki} from "../src/Siradaki.sol";
import {KayitMasasi} from "../src/KayitMasasi.sol";

contract SiradakiTest is SiradakiBase {
    // ================================================================ etkinlik
    function test_CreateEvent_OnlyApprovedOrganizer() public {
        vm.prank(u(0));
        vm.expectRevert(Siradaki.NotOrganizer.selector);
        s.createEvent("x", 10, 1, PRICE, doorsBy);
    }

    function test_CreateEvent_BadParams() public {
        vm.startPrank(org);
        vm.expectRevert(Siradaki.BadParams.selector);
        s.createEvent("x", 0, 0, PRICE, doorsBy);
        vm.expectRevert(Siradaki.BadParams.selector);
        s.createEvent("x", 2, 3, PRICE, doorsBy);
        vm.expectRevert(Siradaki.BadParams.selector);
        s.createEvent("x", 2, 0, 0, doorsBy);
        vm.expectRevert(Siradaki.BadParams.selector);
        s.createEvent("x", 2, 0, PRICE, uint64(block.timestamp));
        vm.stopPrank();
    }

    // ================================================================ satis
    function test_Buy_MovesMoneyAndMints() public {
        uint256 before = tl.balanceOf(u(0));
        uint256 id = _buy(0);
        assertEq(s.ownerOf(id), u(0));
        assertEq(s.ticketOf(ev, u(0)), id);
        assertEq(tl.balanceOf(u(0)), before - PRICE);
        assertEq(_ev().revenue, PRICE);
        _assertVault();
    }

    function test_Buy_NoApproveNeeded() public view {
        assertEq(tl.allowance(u(0), address(s)), type(uint256).max);
        assertEq(tl.allowance(u(0), u(1)), 0);
    }

    function test_Buy_RequiresRegistration() public {
        address stranger = makeAddr("stranger");
        vm.prank(stranger);
        vm.expectRevert(Siradaki.NotRegistered.selector);
        s.buy(ev);
    }

    function test_Buy_OnePerPerson() public {
        _buy(0);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.buy(ev);
    }

    function test_Buy_SoldOutRespectsQuota() public {
        _buy(0);
        _buy(1);
        _buy(2);
        vm.prank(u(3));
        vm.expectRevert(Siradaki.SoldOut.selector); // kapasite 4, kota 1
        s.buy(ev);
    }

    function test_Buy_WhileInQueueReverts() public {
        _join(0);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.InQueue.selector);
        s.buy(ev);
    }

    // ================================================================ aktarim yasagi
    function test_Transfer_AllPathsRevert() public {
        uint256 id = _buy(0);
        vm.startPrank(u(0));
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.transferFrom(u(0), u(1), id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.safeTransferFrom(u(0), u(1), id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.safeTransferFrom(u(0), u(1), id, "");
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.approve(u(1), id);
        vm.expectRevert(Siradaki.TransferDisabled.selector);
        s.setApprovalForAll(u(1), true);
        vm.stopPrank();
        assertEq(s.ownerOf(id), u(0));
    }

    // ================================================================ davetiye
    function test_Invite_QuotaFixed() public {
        vm.startPrank(org);
        s.invite(ev, u(5));
        vm.expectRevert(Siradaki.QuotaFull.selector);
        s.invite(ev, u(6));
        vm.stopPrank();
        assertEq(_ev().quota, 1);
        assertEq(_ev().inviteMinted, 1);
    }

    function test_Invite_OnlyOrganizer_NotReturnable() public {
        vm.prank(u(0));
        vm.expectRevert(Siradaki.NotEventOrganizer.selector);
        s.invite(ev, u(5));
        vm.prank(org);
        uint256 id = s.invite(ev, u(5));
        vm.prank(u(5));
        vm.expectRevert(Siradaki.InviteNotReturnable.selector);
        s.returnTicket(id);
    }

    function test_Invite_ToTicketHolderReverts() public {
        _buy(0);
        vm.prank(org);
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.invite(ev, u(0));
    }

    // ================================================================ sira
    function test_Queue_JoinLocksLeaveRefunds() public {
        uint256 before = tl.balanceOf(u(4));
        _join(4);
        assertEq(tl.balanceOf(u(4)), before - PRICE);
        assertTrue(s.inQueue(ev, u(4)));
        _assertVault();
        vm.prank(u(4));
        s.leaveQueue(ev);
        assertEq(tl.balanceOf(u(4)), before);
        assertFalse(s.inQueue(ev, u(4)));
        _assertVault();
    }

    function test_Queue_TicketHolderCannotJoin() public {
        _buy(0);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.HasTicket.selector);
        s.joinQueue(ev);
    }

    function test_Queue_NoDoubleJoin_LeaveNotInQueue() public {
        _join(4);
        vm.prank(u(4));
        vm.expectRevert(Siradaki.InQueue.selector);
        s.joinQueue(ev);
        vm.prank(u(5));
        vm.expectRevert(Siradaki.NotInQueue.selector);
        s.leaveQueue(ev);
    }

    function test_Queue_FifoOrderAfterMiddleLeave() public {
        _join(4);
        _join(5);
        _join(6);
        vm.prank(u(5));
        s.leaveQueue(ev);
        address[] memory q = s.queue(ev);
        assertEq(q.length, 2);
        assertEq(q[0], u(4));
        assertEq(q[1], u(6));
    }

    // ================================================================ aninda takas
    function test_Instant_CrowdedQueueGoesToHead() public {
        uint256 id = _buy(0);
        _join(4);
        _join(5);
        _join(6);
        uint256 sellerBefore = tl.balanceOf(u(0));
        _return(0, id);
        assertEq(s.ownerOf(id), u(4), "bilet siranin basina");
        assertEq(s.ticketOf(ev, u(4)), id);
        assertEq(s.ticketOf(ev, u(0)), 0);
        assertEq(tl.balanceOf(u(0)), sellerBefore + PRICE, "para ayni islemde");
        assertFalse(s.inQueue(ev, u(4)));
        assertEq(s.queueLength(ev), 2);
        assertEq(_ev().drawBlock, 0);
        _assertVault();
    }

    /// Sloganin testi: satici tanidigini sokmak istese de bilet baştakine gider.
    function test_Instant_SellerCannotChooseBuyer() public {
        uint256 id = _buy(0);
        _join(4);
        _join(5);
        _join(7); // saticinin tanidigi en sonda
        _return(0, id);
        assertEq(s.ownerOf(id), u(4));
        assertTrue(s.inQueue(ev, u(7)));
    }

    function test_Instant_NotWhenReturnPending() public {
        uint256 a = _buy(0);
        uint256 b = _buy(1);
        _join(4);
        _return(0, a); // sira kisa (1): havuza, kura kurulur
        _join(5);
        _join(6);
        _return(1, b); // sira 3 ama bekleyen iade var: havuza
        assertEq(s.ownerOf(b), u(1));
        assertEq(_ev().poolCount, 2);
    }

    // ================================================================ kura
    function test_ShortQueue_ReturnSchedulesDraw() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        assertEq(_ev().drawBlock, block.number + s.DRAW_WINDOW());
        assertEq(s.ownerOf(id), u(0), "kura cekilene kadar bilet saticida");
    }

    function test_EmptyQueue_TimerStartsWithFirstBuyer() public {
        uint256 id = _buy(0);
        _return(0, id);
        assertEq(_ev().drawBlock, 0, "alici yokken sayac baslamaz");
        vm.roll(block.number + 500);
        _join(4);
        assertEq(_ev().drawBlock, block.number + s.DRAW_WINDOW());
    }

    function test_Draw_NotBeforeDue() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        vm.roll(_ev().drawBlock);
        vm.expectRevert(Siradaki.DrawNotDue.selector);
        s.draw(ev);
    }

    function test_Draw_AnyoneCanDraw_TicketAndMoneyOneTx() public {
        uint256 id = _buy(0);
        _join(4);
        _join(5);
        _return(0, id);
        uint256 sellerBefore = tl.balanceOf(u(0));
        _passDraw();
        vm.prank(makeAddr("herhangi biri"));
        s.draw(ev);
        address winner = s.ownerOf(id);
        assertTrue(winner == u(4) || winner == u(5));
        assertEq(tl.balanceOf(u(0)), sellerBefore + PRICE);
        assertEq(_ev().drawBlock, 0);
        assertEq(_ev().poolCount, 0);
        assertEq(s.queueLength(ev), 1);
        _assertVault();
    }

    function test_Draw_JoinAfterDueUsesOldList() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        _passDraw();
        _join(5); // gec gelen: once kura eski listeyle (yalnizca u4) cekilir
        assertEq(s.ownerOf(id), u(4));
        assertTrue(s.inQueue(ev, u(5)));
    }

    function test_Draw_LeaveAfterDueWinnerKeepsTicket() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        _passDraw();
        vm.prank(u(4));
        s.leaveQueue(ev); // cikmak isterken kazandi: bilet onun, islem basarili
        assertEq(s.ownerOf(id), u(4));
    }

    function test_Draw_RescheduledAfter256Blocks() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        uint64 db = _ev().drawBlock;
        vm.roll(db + 300); // blockhash artik 0
        s.draw(ev);
        assertEq(_ev().drawBlock, block.number + s.DRAW_WINDOW());
        assertEq(s.ownerOf(id), u(0));
    }

    function test_Draw_SecondReturnReschedules() public {
        uint256 a = _buy(0);
        uint256 b = _buy(1);
        _join(4);
        _join(5);
        _return(0, a);
        _return(1, b);
        _passDraw();
        s.draw(ev);
        assertEq(_ev().poolCount, 1);
        assertEq(_ev().drawBlock, block.number + s.DRAW_WINDOW(), "kalan iade icin yeni kura");
        _passDraw();
        s.draw(ev);
        assertEq(_ev().poolCount, 0);
        assertEq(s.queueLength(ev), 0);
        assertTrue(s.ownerOf(a) != u(0) && s.ownerOf(b) != u(1));
    }

    function test_Draw_LastBuyerLeavingCancelsDraw() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        vm.prank(u(4));
        s.leaveQueue(ev);
        assertEq(_ev().drawBlock, 0);
    }

    function test_CancelReturn_OnlyWithoutBuyers() public {
        uint256 id = _buy(0);
        _return(0, id);
        vm.prank(u(0));
        s.cancelReturn(id); // alici yok: vazgecebilir
        _return(0, id);
        _join(4);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.DrawPending.selector); // alici var: kura begenilmezse vazgecemez
        s.cancelReturn(id);
    }

    /// 10 aday, 300 kura: tanidigin (u4) kazanma sayisi beklenen ~30, kabul araligi 10-60
    function test_Draw_Fairness_Lottery() public {
        uint256 wins;
        uint256 rounds = 300;
        for (uint256 k = 0; k < rounds; k++) {
            vm.prank(org);
            uint256 e2 = s.createEvent("adalet", 1, 0, 1, doorsBy);
            vm.prank(u(11));
            uint256 id = s.buy(e2);
            vm.prank(u(11));
            s.returnTicket(id); // sira bos: havuza
            for (uint256 i = 0; i < 10; i++) {
                vm.prank(u(i));
                s.joinQueue(e2); // ilk alici sayaci baslatir, digerleri 100 blok icinde katilir
            }
            uint64 db = s.getEvent(e2).drawBlock;
            vm.roll(db + 1);
            vm.setBlockhash(db, keccak256(abi.encode("tur", k)));
            s.draw(e2);
            if (s.ownerOf(id) == u(4)) wins++;
            for (uint256 i = 0; i < 10; i++) {
                if (s.inQueue(e2, u(i))) {
                    vm.prank(u(i));
                    s.leaveQueue(e2);
                }
            }
        }
        emit log_named_uint("tanidigin kazanma sayisi (beklenen ~30)", wins);
        assertGe(wins, 10);
        assertLe(wins, 60);
    }

    // ================================================================ kapi
    function _openWithTicket() internal returns (uint256 id) {
        id = _buy(0);
        vm.startPrank(org);
        s.setGate(ev, gate, true);
        s.openDoors(ev);
        vm.stopPrank();
    }

    function test_Redeem_ValidGateSignature() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.roll(block.number + 20);
        vm.prank(u(0));
        s.redeem(id, b, sig);
        (,, bool used,,) = s.tickets(id);
        assertTrue(used);
    }

    function test_Redeem_StaleAfter60Blocks() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.roll(block.number + 61);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.StaleCode.selector);
        s.redeem(id, b, sig);
    }

    function test_Redeem_ExactlyAt60Blocks() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.roll(block.number + 60);
        vm.prank(u(0));
        s.redeem(id, b, sig);
    }

    function test_Redeem_FutureBlock() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number + 5);
        bytes memory sig = _gateSig(ev, b);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.FutureCode.selector);
        s.redeem(id, b, sig);
    }

    function test_Redeem_UnknownGate() public {
        uint256 id = _openWithTicket();
        vm.prank(org);
        s.setGate(ev, gate, false);
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.BadGateSig.selector);
        s.redeem(id, b, sig);
    }

    function test_Redeem_OtherEventsCode() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev + 1, b); // baska etkinligin QR'i
        vm.prank(u(0));
        vm.expectRevert(Siradaki.BadGateSig.selector);
        s.redeem(id, b, sig);
    }

    function test_Redeem_NotOwnerAndTwice() public {
        uint256 id = _openWithTicket();
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.prank(u(1));
        vm.expectRevert(Siradaki.NotOwner.selector);
        s.redeem(id, b, sig);
        vm.prank(u(0));
        s.redeem(id, b, sig);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.AlreadyUsed.selector);
        s.redeem(id, b, sig);
    }

    function test_Redeem_BeforeDoorsOpen() public {
        uint256 id = _buy(0);
        vm.prank(org);
        s.setGate(ev, gate, true);
        uint64 b = uint64(block.number);
        bytes memory sig = _gateSig(ev, b);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.WrongStatus.selector);
        s.redeem(id, b, sig);
    }

    // ================================================================ kapilar, gelir, iptal
    function test_OpenDoors_DrawsDueAndStopsSales() public {
        uint256 id = _buy(0);
        _join(4);
        _return(0, id);
        _passDraw();
        vm.prank(org);
        s.openDoors(ev);
        assertEq(s.ownerOf(id), u(4), "zamani gelen kura once cekildi");
        vm.prank(u(5));
        vm.expectRevert(Siradaki.SalesClosed.selector);
        s.buy(ev);
    }

    function test_OpenDoors_QueueStillRefunds() public {
        _join(4);
        vm.prank(org);
        s.openDoors(ev);
        uint256 before = tl.balanceOf(u(4));
        vm.prank(u(4));
        s.leaveQueue(ev);
        assertEq(tl.balanceOf(u(4)), before + PRICE);
    }

    function test_Withdraw_OnceAfterOpen() public {
        _buy(0);
        _buy(1);
        vm.prank(org);
        vm.expectRevert(Siradaki.WrongStatus.selector);
        s.withdraw(ev);
        vm.startPrank(org);
        s.openDoors(ev);
        s.withdraw(ev);
        vm.expectRevert(Siradaki.AlreadyWithdrawn.selector);
        s.withdraw(ev);
        vm.stopPrank();
        assertEq(tl.balanceOf(org), 2 * PRICE);
        _assertVault();
    }

    function test_Cancel_StrangerOnlyAfterDoorsBy() public {
        vm.prank(u(9));
        vm.expectRevert(Siradaki.CannotCancel.selector);
        s.cancelEvent(ev);
        vm.warp(doorsBy + 1);
        vm.prank(u(9));
        s.cancelEvent(ev);
        assertEq(uint8(_ev().status), uint8(Siradaki.Status.Cancelled));
    }

    function test_Cancel_RefundsEveryone() public {
        uint256 a = _buy(0);
        _join(4);
        vm.prank(org);
        uint256 inv = s.invite(ev, u(5));
        uint256 b0 = tl.balanceOf(u(0));
        vm.prank(org);
        s.cancelEvent(ev);
        vm.prank(u(0));
        s.claimRefund(a);
        assertEq(tl.balanceOf(u(0)), b0 + PRICE);
        vm.prank(u(0));
        vm.expectRevert(Siradaki.AlreadyRefunded.selector);
        s.claimRefund(a);
        vm.prank(u(5));
        vm.expectRevert(Siradaki.InviteNotReturnable.selector);
        s.claimRefund(inv);
        vm.prank(u(4));
        s.leaveQueue(ev);
        assertEq(tl.balanceOf(address(s)), 0, "kasa bosaldi");
    }

    function test_Cancel_NotAfterOpen() public {
        vm.startPrank(org);
        s.openDoors(ev);
        vm.expectRevert(Siradaki.WrongStatus.selector);
        s.cancelEvent(ev);
        vm.stopPrank();
    }

    // ================================================================ kayit masasi
    function test_Masa_BatchGivesMonAndMoney_SkipsDuplicates() public {
        address[] memory batch = new address[](3);
        batch[0] = makeAddr("yeni1");
        batch[1] = makeAddr("yeni2");
        batch[2] = u(0); // zaten kayitli
        uint256 before = u(0).balance;
        vm.prank(server);
        masa.registerBatch(batch);
        assertTrue(masa.registered(batch[0]));
        assertEq(batch[0].balance, GAS_DROP);
        assertEq(tl.balanceOf(batch[1]), MONEY_DROP);
        assertEq(u(0).balance, before, "tekrar MON verilmez");
    }

    function test_Masa_OnlyOperator() public {
        address[] memory batch = new address[](1);
        batch[0] = makeAddr("yeni");
        vm.prank(u(0));
        vm.expectRevert(KayitMasasi.NotOperator.selector);
        masa.registerBatch(batch);
    }

    function test_Masa_EmptyPoolStillRegisters() public {
        vm.prank(owner);
        masa.sweep(payable(owner));
        address[] memory batch = new address[](1);
        batch[0] = makeAddr("yeni");
        vm.prank(server);
        masa.registerBatch(batch);
        assertTrue(masa.registered(batch[0]));
        assertEq(batch[0].balance, 0);
    }

    // ================================================================ gas (sabit limitler icin)
    function test_Gas_Report() public {
        uint256 g;
        vm.prank(u(0));
        g = gasleft();
        uint256 id = s.buy(ev);
        emit log_named_uint("buy", g - gasleft());
        vm.prank(u(4));
        g = gasleft();
        s.joinQueue(ev);
        emit log_named_uint("joinQueue", g - gasleft());
        _join(5);
        _join(6);
        vm.prank(u(0));
        g = gasleft();
        s.returnTicket(id);
        emit log_named_uint("returnTicket (aninda takas)", g - gasleft());
        uint256 id2 = _buy(1);
        vm.prank(u(1));
        g = gasleft();
        s.returnTicket(id2);
        emit log_named_uint("returnTicket (havuz + kura)", g - gasleft());
        _passDraw();
        g = gasleft();
        s.draw(ev);
        emit log_named_uint("draw", g - gasleft());
        vm.prank(u(6));
        g = gasleft();
        s.leaveQueue(ev);
        emit log_named_uint("leaveQueue", g - gasleft());
    }
}
