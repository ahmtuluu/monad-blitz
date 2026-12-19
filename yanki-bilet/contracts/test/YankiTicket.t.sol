// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {YankiTicket} from "../src/YankiTicket.sol";

contract YankiTicketBase is Test {
    YankiTicket t;

    address admin = makeAddr("admin");
    address minter = makeAddr("minter"); // backend relayer
    address organizer = makeAddr("organizer");
    address gate = makeAddr("gate");
    address gate2 = makeAddr("gate2");

    address alice;
    uint256 aliceKey;
    address bob;
    uint256 bobKey;
    address carol = makeAddr("carol");
    address dave = makeAddr("dave");

    bytes32 constant H_ALICE = keccak256("holder-alice");
    bytes32 constant H_BOB = keccak256("holder-bob");
    bytes32 constant H_CAROL = keccak256("holder-carol");
    bytes32 constant H_DAVE = keccak256("holder-dave");

    uint64 doorsOpen;
    uint64 endTime;
    uint256 ev;

    uint16 constant GATE_ID = 1;
    bytes constant CODE = hex"a1b2c3d4e5f6";

    function setUp() public virtual {
        (alice, aliceKey) = makeAddrAndKey("alice");
        (bob, bobKey) = makeAddrAndKey("bob");
        vm.warp(1_000_000);
        vm.roll(100);
        t = new YankiTicket(admin, minter);
        bytes32 orgRole = t.ORGANIZER_ROLE();
        vm.prank(admin);
        t.grantRole(orgRole, organizer);

        doorsOpen = uint64(block.timestamp + 1 days);
        endTime = doorsOpen + 6 hours;
        // kapasite 5, davetiye kotasi 2 => 3 halka acik bilet; kisi basi 2
        vm.prank(organizer);
        ev = t.createEvent(5, 2, 150_000, 2, doorsOpen, endTime);
        vm.prank(organizer);
        t.setGate(ev, gate, GATE_ID, true);
    }

    // ---------------------------------------------------------------- yardimcilar
    function _mint(address to, bytes32 holder, bytes32 purchaser) internal returns (uint256 id) {
        vm.prank(minter);
        id = t.mint(ev, to, holder, purchaser);
    }

    function _sigList(uint256 key, uint256 tokenId, uint256 deadline) internal view returns (bytes memory) {
        address owner = vm.addr(key);
        bytes32 structHash = keccak256(abi.encode(t.LIST_TYPEHASH(), tokenId, t.sigNonces(owner), deadline));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", t.domainSeparator(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }

    function _list(uint256 key, uint256 tokenId) internal {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(key, tokenId, deadline);
        t.listForReturn(tokenId, deadline, sig);
    }

    function _join(address user, bytes32 holder) internal {
        vm.prank(minter);
        t.joinWaitlist(ev, user, holder);
    }

    function _reservedFor(uint256 tokenId) internal view returns (address r) {
        (,,,,, r,) = t.tickets(tokenId);
    }

    function _flags(uint256 tokenId) internal view returns (bytes32 holder, bool used, bool listed) {
        (, holder,, used, listed,,) = t.tickets(tokenId);
    }

    function _openDoors() internal {
        vm.warp(doorsOpen);
    }

    function _challenge(uint64 slot, bytes memory code) internal {
        bytes32 h = t.codeHashOf(ev, GATE_ID, slot, code);
        vm.prank(gate);
        t.setChallenge(ev, slot, h);
    }

    function _eventCounts() internal view returns (uint32 publicMinted, uint32 inviteMinted, uint32 quota) {
        (,, quota, publicMinted, inviteMinted,,,,,) = t.events(ev);
    }
}

contract YankiTicketTest is YankiTicketBase {
    // ================================================================ etkinlik
    function test_CreateEvent_OnlyOrganizer() public {
        bytes32 role = t.ORGANIZER_ROLE(); // prank'tan ONCE oku
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, alice, role));
        t.createEvent(10, 1, 1, 1, doorsOpen, endTime);
    }

    function test_CreateEvent_QuotaAboveCapacityReverts() public {
        vm.prank(organizer);
        vm.expectRevert(YankiTicket.BadParams.selector);
        t.createEvent(10, 11, 1, 1, doorsOpen, endTime);
    }

    function test_CreateEvent_BadTimesRevert() public {
        vm.startPrank(organizer);
        vm.expectRevert(YankiTicket.BadParams.selector);
        t.createEvent(10, 1, 1, 1, uint64(block.timestamp), endTime);
        vm.expectRevert(YankiTicket.BadParams.selector);
        t.createEvent(10, 1, 1, 1, doorsOpen, doorsOpen);
        vm.stopPrank();
    }

    // ================================================================ basim
    function test_Mint_RespectsPublicCapacity() public {
        _mint(alice, H_ALICE, H_ALICE);
        _mint(alice, H_ALICE, H_ALICE);
        _mint(bob, H_BOB, H_BOB);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.CapacityFull.selector); // 5 - 2 kota = 3
        t.mint(ev, carol, H_CAROL, H_CAROL);
    }

    function test_Mint_BuyerLimit() public {
        _mint(alice, H_ALICE, H_ALICE);
        _mint(bob, H_BOB, H_ALICE); // arkadasina
        vm.prank(minter);
        vm.expectRevert(YankiTicket.BuyerLimit.selector);
        t.mint(ev, carol, H_CAROL, H_ALICE);
    }

    function test_Mint_HolderLimit() public {
        _mint(alice, H_ALICE, H_ALICE);
        _mint(alice, H_ALICE, H_BOB);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.HolderLimit.selector);
        t.mint(ev, alice, H_ALICE, H_CAROL);
    }

    function test_Mint_OnlyMinter() public {
        bytes32 role = t.MINTER_ROLE(); // prank'tan ONCE oku
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, alice, role));
        t.mint(ev, alice, H_ALICE, H_ALICE);
    }

    function test_Mint_ClosedAfterDoorsOpen() public {
        _openDoors();
        vm.prank(minter);
        vm.expectRevert(YankiTicket.SalesClosed.selector);
        t.mint(ev, alice, H_ALICE, H_ALICE);
    }

    function test_Mint_ToFriend_CountsForPurchaser() public {
        uint256 id = _mint(bob, H_BOB, H_ALICE);
        assertEq(t.ownerOf(id), bob);
        assertEq(t.purchasedBy(ev, H_ALICE), 1);
        assertEq(t.purchasedBy(ev, H_BOB), 0);
        assertEq(t.heldBy(ev, H_BOB), 1);
        (bytes32 holder,,) = _flags(id);
        assertEq(holder, H_BOB); // kapida Bob'un fotografi cikar
    }

    function test_Mint_HolderMismatch() public {
        _mint(alice, H_ALICE, H_ALICE);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.HolderMismatch.selector);
        t.mint(ev, alice, H_BOB, H_BOB); // ayni cuzdan baska kisi adina bilet tutamaz
    }

    // ================================================================ davetiye kotasi
    function test_MintInvite_RespectsQuota() public {
        vm.startPrank(minter);
        t.mintInvite(ev, carol, H_CAROL);
        t.mintInvite(ev, dave, H_DAVE);
        vm.expectRevert(YankiTicket.QuotaFull.selector);
        t.mintInvite(ev, alice, H_ALICE);
        vm.stopPrank();
        (uint32 pub, uint32 inv, uint32 quota) = _eventCounts();
        assertEq(inv, 2);
        assertEq(quota, 2);
        assertEq(pub, 0);
    }

    function test_Invite_DoesNotEatPublicCapacity() public {
        vm.prank(minter);
        t.mintInvite(ev, carol, H_CAROL);
        _mint(alice, H_ALICE, H_ALICE);
        _mint(alice, H_ALICE, H_ALICE);
        _mint(bob, H_BOB, H_BOB); // 3 halka acik hala mumkun
        (uint32 pub,,) = _eventCounts();
        assertEq(pub, 3);
    }

    function test_Organizer_CannotMint() public {
        bytes32 role = t.MINTER_ROLE();
        vm.startPrank(organizer);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, organizer, role));
        t.mint(ev, organizer, H_DAVE, H_DAVE);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, organizer, role));
        t.mintInvite(ev, organizer, H_DAVE);
        vm.stopPrank();
    }

    function test_Invite_IsNonTransferable() public {
        vm.prank(minter);
        uint256 id = t.mintInvite(ev, carol, H_CAROL);
        vm.prank(carol);
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.transferFrom(carol, dave, id);
    }

    // ================================================================ aktarim yasagi (T2)
    function test_Transfer_Reverts_AllPaths() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        vm.startPrank(alice);
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.transferFrom(alice, bob, id);
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.safeTransferFrom(alice, bob, id);
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.safeTransferFrom(alice, bob, id, "");
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.approve(bob, id);
        vm.expectRevert(YankiTicket.TransferDisabled.selector);
        t.setApprovalForAll(bob, true);
        vm.stopPrank();
        assertEq(t.ownerOf(id), alice);
    }

    // ================================================================ iade imzasi (EIP-712)
    function test_ListForReturn_ValidSig() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        vm.prank(minter); // relayer gonderir
        _list(aliceKey, id);
        (,, bool listed) = _flags(id);
        assertTrue(listed);
        assertEq(t.sigNonces(alice), 1);
        assertEq(t.poolLength(ev), 1); // kimse beklemiyordu
    }

    function test_ListForReturn_BadSig() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(bobKey, id, deadline); // Bob, Alice'in biletini birakmaya calisiyor
        vm.expectRevert(YankiTicket.BadSignature.selector);
        t.listForReturn(id, deadline, sig);
    }

    function test_ListForReturn_Expired() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(aliceKey, id, deadline);
        vm.warp(deadline + 1);
        vm.expectRevert(YankiTicket.Expired.selector);
        t.listForReturn(id, deadline, sig);
    }

    function test_ListForReturn_Replay() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(aliceKey, id, deadline);
        t.listForReturn(id, deadline, sig);
        vm.expectRevert(YankiTicket.BadSignature.selector); // nonce artti
        t.listForReturn(id, deadline, sig);
    }

    function test_ListForReturn_UsedTicket() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        _openDoors();
        _challenge(1, CODE);
        vm.prank(alice);
        t.redeem(id, GATE_ID, 1, CODE);
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(aliceKey, id, deadline);
        vm.expectRevert(YankiTicket.AlreadyUsed.selector);
        t.listForReturn(id, deadline, sig);
    }

    function test_ListForReturn_AfterDoorsOpenReverts() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        _openDoors();
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(aliceKey, id, deadline);
        vm.expectRevert(YankiTicket.SalesClosed.selector);
        t.listForReturn(id, deadline, sig);
    }

    // ================================================================ bekleme listesi
    function test_Waitlist_FIFO() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        uint256 a2 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _join(dave, H_DAVE);
        _list(aliceKey, a1);
        _list(aliceKey, a2);
        assertEq(_reservedFor(a1), carol);
        assertEq(_reservedFor(a2), dave);
    }

    function test_Waitlist_NoDuplicate() public {
        _join(carol, H_CAROL);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.AlreadyInWaitlist.selector);
        t.joinWaitlist(ev, carol, H_CAROL);
    }

    function test_Waitlist_HolderAtLimitCannotJoin() public {
        _mint(bob, H_BOB, H_BOB);
        _mint(bob, H_BOB, H_BOB);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.HolderLimit.selector);
        t.joinWaitlist(ev, bob, H_BOB);
    }

    function test_Waitlist_SkipsHolderWhoReachedLimit() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(bob, H_BOB); // Bob 0 biletle siraya girdi
        _join(carol, H_CAROL);
        _mint(bob, H_BOB, H_BOB); // sonra 2 bilet aldi
        _mint(bob, H_BOB, H_CAROL);
        _list(aliceKey, a1);
        assertEq(_reservedFor(a1), carol); // Bob atlandi
    }

    function test_Seller_CannotReserveOwnTicket() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(alice, H_ALICE); // satici da sirada (1 bileti var, limit 2)
        _join(carol, H_CAROL);
        _list(aliceKey, a1);
        assertEq(_reservedFor(a1), carol);
    }

    function test_Pool_ListedBeforeAnyoneWaits() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _list(aliceKey, a1);
        assertEq(_reservedFor(a1), address(0));
        _join(carol, H_CAROL);
        assertEq(_reservedFor(a1), carol);
        assertEq(t.poolLength(ev), 0);
    }

    function test_Waitlist_MaxSkips() public {
        // Buyuk etkinlik: 12 kisi siraya girer, sonra her biri 2 bilet alip limitini doldurur.
        // Ardindan 1 uygun kisi (Carol) siraya girer. Havuza birakilan bilet 10+ atlamadan sonra durmali.
        address[] memory full = new address[](12);
        for (uint256 i = 0; i < 12; i++) {
            full[i] = address(uint160(0x1000 + i));
        }
        vm.prank(organizer);
        uint256 big = t.createEvent(100, 0, 1, 2, doorsOpen, endTime);
        for (uint256 i = 0; i < 12; i++) {
            vm.prank(minter);
            t.joinWaitlist(big, full[i], keccak256(abi.encode("full", i)));
        }
        for (uint256 i = 0; i < 12; i++) {
            vm.startPrank(minter);
            t.mint(big, full[i], keccak256(abi.encode("full", i)), keccak256(abi.encode("p", i)));
            t.mint(big, full[i], keccak256(abi.encode("full", i)), keccak256(abi.encode("p", i)));
            vm.stopPrank();
        }
        vm.prank(minter);
        t.joinWaitlist(big, carol, H_CAROL);
        vm.prank(minter);
        uint256 id = t.mint(big, alice, H_ALICE, H_ALICE);
        _list(aliceKey, id);
        assertEq(_reservedFor(id), address(0), "10+ atlamadan sonra durmali");
        assertEq(t.poolLength(big), 1);
        t.matchPool(big); // kalan kuyrugu isler
        assertEq(_reservedFor(id), carol);
    }

    // ================================================================ rezervasyon ve ikinci el
    function test_Reservation_Complete() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _list(aliceKey, a1);
        vm.prank(minter);
        t.completeResale(a1);
        assertEq(t.ownerOf(a1), carol);
        (bytes32 holder,, bool listed) = _flags(a1);
        assertEq(holder, H_CAROL, "kapida alicinin fotografi cikmali");
        assertFalse(listed);
        assertEq(_reservedFor(a1), address(0));
        assertEq(t.heldBy(ev, H_ALICE), 0);
        assertEq(t.heldBy(ev, H_CAROL), 1);
    }

    function test_Resale_OnlyMinter() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _list(aliceKey, a1);
        bytes32 role = t.MINTER_ROLE(); // prank'tan ONCE oku
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, alice, role));
        t.completeResale(a1);
    }

    function test_Reservation_Expire_NextInLine() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _join(dave, H_DAVE);
        _list(aliceKey, a1);
        vm.expectRevert(YankiTicket.ReservationActive.selector);
        t.expireReservation(a1);
        vm.warp(block.timestamp + 15 minutes + 1);
        t.expireReservation(a1);
        assertEq(_reservedFor(a1), dave);
    }

    function test_CompleteAfterExpiry_Reverts() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _list(aliceKey, a1);
        vm.warp(block.timestamp + 15 minutes + 1);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.Expired.selector);
        t.completeResale(a1);
    }

    function test_CompleteResale_NotReserved() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _list(aliceKey, a1);
        vm.prank(minter);
        vm.expectRevert(YankiTicket.NotReserved.selector);
        t.completeResale(a1);
    }

    function test_SellerLimit_DecreasesOnlyAfterSale() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _mint(alice, H_ALICE, H_ALICE);
        _list(aliceKey, a1);
        assertEq(t.heldBy(ev, H_ALICE), 2); // #C8: havuza birakmak limiti bosaltmaz
        vm.prank(minter);
        vm.expectRevert(YankiTicket.HolderLimit.selector);
        t.mint(ev, alice, H_ALICE, H_BOB);
    }

    function test_UnlistAfterDoorsOpen() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _list(aliceKey, a1);
        vm.expectRevert(YankiTicket.SalesClosed.selector);
        t.unlistAfterDoorsOpen(a1);
        _openDoors();
        t.unlistAfterDoorsOpen(a1);
        (,, bool listed) = _flags(a1);
        assertFalse(listed);
        _challenge(1, CODE);
        vm.prank(alice);
        t.redeem(a1, GATE_ID, 1, CODE); // bilet saticiya geri dondu, kullanilabilir
    }

    // ================================================================ kapi yetkisi
    function test_SetGate_OnlyOrganizer() public {
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NotOrganizer.selector);
        t.setGate(ev, alice, 2, true);
    }

    function test_SetGate_IdTaken() public {
        vm.prank(organizer);
        vm.expectRevert(YankiTicket.GateIdTaken.selector);
        t.setGate(ev, gate2, GATE_ID, true);
    }

    function test_SetGate_Revoke() public {
        vm.prank(organizer);
        t.setGate(ev, gate, 0, false);
        _openDoors();
        vm.prank(gate);
        vm.expectRevert(YankiTicket.NotGate.selector);
        t.setChallenge(ev, 1, bytes32(uint256(1)));
    }

    function test_SetChallenge_OnlyGateOfEvent() public {
        _openDoors();
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NotGate.selector);
        t.setChallenge(ev, 1, bytes32(uint256(1)));
    }

    function test_SetChallenge_NoOverwrite() public {
        _openDoors();
        _challenge(1, CODE);
        vm.prank(gate);
        vm.expectRevert(YankiTicket.ChallengeExists.selector);
        t.setChallenge(ev, 1, bytes32(uint256(1)));
    }

    function test_SetChallenge_OutsideDoorWindow() public {
        vm.prank(gate);
        vm.expectRevert(YankiTicket.OutsideDoorWindow.selector);
        t.setChallenge(ev, 1, bytes32(uint256(1)));
        vm.warp(endTime + 1);
        vm.prank(gate);
        vm.expectRevert(YankiTicket.OutsideDoorWindow.selector);
        t.setChallenge(ev, 1, bytes32(uint256(1)));
    }

    // ================================================================ kapida giris (redeem)
    function _readyAtDoor() internal returns (uint256 id) {
        id = _mint(alice, H_ALICE, H_ALICE);
        _openDoors();
        _challenge(1, CODE);
        vm.roll(block.number + 3); // ses + onay gecikmesi
    }

    function test_Redeem_ValidCode() public {
        uint256 id = _readyAtDoor();
        vm.prank(alice);
        t.redeem(id, GATE_ID, 1, CODE);
        (, bool used,) = _flags(id);
        assertTrue(used);
    }

    function test_Redeem_WrongCode() public {
        uint256 id = _readyAtDoor();
        vm.prank(alice);
        vm.expectRevert(YankiTicket.BadCode.selector);
        t.redeem(id, GATE_ID, 1, hex"00");
    }

    function test_Redeem_StaleCode() public {
        uint256 id = _readyAtDoor();
        vm.roll(block.number + 10); // toplam 13 blok > WINDOW_BLOCKS (10)
        vm.prank(alice);
        vm.expectRevert(YankiTicket.StaleCode.selector);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_LastBlockOfWindow() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        _openDoors();
        _challenge(1, CODE);
        vm.roll(block.number + 10);
        vm.prank(alice);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_WrongSlot() public {
        uint256 id = _readyAtDoor();
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NoChallenge.selector);
        t.redeem(id, GATE_ID, 2, CODE);
    }

    function test_Redeem_OtherGatesSlotWithSameCode() public {
        uint256 id = _readyAtDoor();
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NoChallenge.selector);
        t.redeem(id, 2, 1, CODE);
    }

    function test_Redeem_OtherEventsCode() public {
        // ikinci etkinlik + kapisi, ayni slot ve ayni kod
        vm.prank(organizer);
        uint256 ev2 = t.createEvent(10, 0, 1, 2, doorsOpen, endTime);
        vm.prank(organizer);
        t.setGate(ev2, gate2, GATE_ID, true);
        vm.prank(minter);
        uint256 id2 = t.mint(ev2, bob, H_BOB, H_BOB);
        _readyAtDoor(); // ev1'de slot 1 icin CODE yazildi
        vm.prank(bob);
        vm.expectRevert(YankiTicket.NoChallenge.selector); // ev2'de bu slot icin challenge yok
        t.redeem(id2, GATE_ID, 1, CODE);
    }

    function test_Redeem_NotOwner() public {
        uint256 id = _readyAtDoor();
        vm.prank(bob);
        vm.expectRevert(YankiTicket.NotOwner.selector);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_Twice() public {
        uint256 id = _readyAtDoor();
        vm.prank(alice);
        t.redeem(id, GATE_ID, 1, CODE);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.AlreadyUsed.selector);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_ListedTicket() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        _list(aliceKey, id);
        _openDoors();
        _challenge(1, CODE);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.AlreadyListed.selector);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_Redeem_BeforeDoorsOpen() public {
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.OutsideDoorWindow.selector);
        t.redeem(id, GATE_ID, 1, CODE);
    }

    function test_RejectAtGate() public {
        uint256 id = _readyAtDoor();
        vm.prank(gate);
        vm.expectRevert(YankiTicket.NotUsed.selector);
        t.rejectAtGate(id);
        vm.prank(alice);
        t.redeem(id, GATE_ID, 1, CODE);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NotGate.selector);
        t.rejectAtGate(id);
        vm.prank(gate);
        t.rejectAtGate(id);
    }

    function test_ResoldTicket_BuyerRedeems_SellerCannot() public {
        uint256 a1 = _mint(alice, H_ALICE, H_ALICE);
        _join(carol, H_CAROL);
        _list(aliceKey, a1);
        vm.prank(minter);
        t.completeResale(a1);
        _openDoors();
        _challenge(1, CODE);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.NotOwner.selector);
        t.redeem(a1, GATE_ID, 1, CODE);
        vm.prank(carol);
        t.redeem(a1, GATE_ID, 1, CODE);
    }

    // ================================================================ fuzz
    function testFuzz_WrongCodeAlwaysReverts(bytes calldata guess, uint64 slot) public {
        vm.assume(keccak256(guess) != keccak256(CODE));
        uint256 id = _mint(alice, H_ALICE, H_ALICE);
        _openDoors();
        bytes32 h = t.codeHashOf(ev, GATE_ID, slot, CODE);
        vm.prank(gate);
        t.setChallenge(ev, slot, h);
        vm.prank(alice);
        vm.expectRevert(YankiTicket.BadCode.selector);
        t.redeem(id, GATE_ID, slot, guess);
    }

    // ================================================================ gas olcumu (sabit limitler icin)
    function test_Gas_Report() public {
        uint256 g;
        vm.prank(minter);
        g = gasleft();
        uint256 id = t.mint(ev, alice, H_ALICE, H_ALICE);
        emit log_named_uint("mint (ilk bilet)", g - gasleft());

        _join(carol, H_CAROL);
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sigList(aliceKey, id, deadline);
        g = gasleft();
        t.listForReturn(id, deadline, sig);
        emit log_named_uint("listForReturn (+rezervasyon)", g - gasleft());

        vm.prank(minter);
        g = gasleft();
        t.completeResale(id);
        emit log_named_uint("completeResale", g - gasleft());

        _openDoors();
        bytes32 h = t.codeHashOf(ev, GATE_ID, 1, CODE);
        vm.prank(gate);
        g = gasleft();
        t.setChallenge(ev, 1, h);
        emit log_named_uint("setChallenge", g - gasleft());

        vm.prank(carol);
        g = gasleft();
        t.redeem(id, GATE_ID, 1, CODE);
        emit log_named_uint("redeem", g - gasleft());
    }
}
