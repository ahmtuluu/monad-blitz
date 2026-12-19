// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {YankiTicket} from "../src/YankiTicket.sol";

/// Rastgele islem dizileri uretir: basim, davetiye, havuza birakma, siraya girme, ikinci el, sure dolumu,
/// aktarim denemesi, kapida giris. Her dizi sonunda YankiTicketInvariants'taki kurallar kontrol edilir.
contract Handler is Test {
    YankiTicket public t;
    uint256 public ev;
    address public minter;
    address public gate;
    uint16 constant GATE_ID = 1;
    uint64 public doorsOpen;

    uint256 constant N = 5;
    address[N] public actors;
    uint256[N] internal keys;

    /// Sahiplik yalnizca basim ve completeResale ile degisebilir (#6): bunu golge kayitla izliyoruz.
    mapping(uint256 => address) public ghostOwner;
    uint256 public ghostOwnerViolations;
    uint64 slotCounter;
    mapping(bytes32 => uint256) public ok; // basarili islem sayaclari (kapsam kontrolu)

    constructor(YankiTicket t_, uint256 ev_, address minter_, address gate_, uint64 doorsOpen_) {
        t = t_;
        doorsOpen = doorsOpen_;
        ev = ev_;
        minter = minter_;
        gate = gate_;
        for (uint256 i = 0; i < N; i++) {
            (actors[i], keys[i]) = makeAddrAndKey(string(abi.encodePacked("actor", vm.toString(i))));
        }
    }

    function holder(uint256 i) public pure returns (bytes32) {
        return keccak256(abi.encode("holder", i));
    }

    function _token(uint256 seed) internal view returns (uint256) {
        uint256 c = t.tokenCount();
        return c == 0 ? 0 : bound(seed, 1, c);
    }

    // ---------------------------------------------------------------- islemler
    function mint(uint256 who, uint256 purchaser) external {
        who = bound(who, 0, N - 1);
        purchaser = bound(purchaser, 0, N - 1);
        vm.prank(minter);
        try t.mint(ev, actors[who], holder(who), holder(purchaser)) returns (uint256 id) {
            ghostOwner[id] = actors[who];
            ok["mint"]++;
        } catch {}
    }

    function mintInvite(uint256 who) external {
        who = bound(who, 0, N - 1);
        vm.prank(minter);
        try t.mintInvite(ev, actors[who], holder(who)) returns (uint256 id) {
            ghostOwner[id] = actors[who];
        } catch {}
    }

    function list(uint256 seed) external {
        uint256 id = _token(seed);
        if (id == 0) return;
        address owner = t.ownerOf(id);
        uint256 key;
        for (uint256 i = 0; i < N; i++) if (actors[i] == owner) key = keys[i];
        uint256 deadline = block.timestamp + 1 hours;
        bytes32 structHash = keccak256(abi.encode(t.LIST_TYPEHASH(), id, t.sigNonces(owner), deadline));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", t.domainSeparator(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        try t.listForReturn(id, deadline, abi.encodePacked(r, s, v)) { ok["list"]++; } catch {}
    }

    function join(uint256 who) external {
        who = bound(who, 0, N - 1);
        vm.prank(minter);
        try t.joinWaitlist(ev, actors[who], holder(who)) {} catch {}
    }

    /// Rastgele bilet yerine rezerve edilmis bir bileti hedefler (yoksa rastgele dener).
    function completeResale(uint256 seed) external {
        uint256 id = _token(seed);
        if (id == 0) return;
        uint256 n = t.tokenCount();
        for (uint256 k = 1; k <= n; k++) {
            (,,,,, address r,) = t.tickets(k);
            if (r != address(0)) { id = k; break; }
        }
        (,,,,, address buyer,) = t.tickets(id);
        vm.prank(minter);
        try t.completeResale(id) {
            ghostOwner[id] = buyer;
            ok["resale"]++;
        } catch {}
    }

    function expire(uint256 seed, uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 0, 20 minutes));
        uint256 id = _token(seed);
        if (id == 0) return;
        try t.expireReservation(id) { ok["expire"]++; } catch {}
    }

    function tryTransfer(uint256 seed, uint256 to) external {
        uint256 id = _token(seed);
        if (id == 0) return;
        address owner = t.ownerOf(id);
        vm.prank(owner);
        try t.transferFrom(owner, actors[bound(to, 0, N - 1)], id) {
            ghostOwnerViolations++;
        } catch {}
    }

    /// Zamani ancak 1/4 olasilikla kapi acilisina sicratir: boylece dizilerin cogu satis doneminde gecer.
    function redeem(uint256 seed, uint256 dt) external {
        if (dt % 4 == 0 && block.timestamp < doorsOpen) vm.warp(doorsOpen);
        uint256 id = _token(seed);
        if (id == 0) return;
        bytes memory code = abi.encodePacked(seed);
        uint64 slot = ++slotCounter;
        bytes32 h = t.codeHashOf(ev, GATE_ID, slot, code);
        vm.prank(gate);
        try t.setChallenge(ev, slot, h) {} catch { return; }
        vm.prank(t.ownerOf(id));
        try t.redeem(id, GATE_ID, slot, code) { ok["redeem"]++; } catch {}
    }

    function unlist(uint256 seed) external {
        uint256 id = _token(seed);
        if (id == 0) return;
        try t.unlistAfterDoorsOpen(id) {} catch {}
    }
}

contract YankiTicketInvariants is Test {
    YankiTicket t;
    Handler h;
    uint256 ev;
    uint32 constant QUOTA = 3;
    uint32 constant CAPACITY = 12;

    function setUp() public {
        vm.warp(1_000_000);
        address admin = makeAddr("admin");
        address minter = makeAddr("minter");
        address organizer = makeAddr("organizer");
        address gate = makeAddr("gate");
        t = new YankiTicket(admin, minter);
        bytes32 role = t.ORGANIZER_ROLE();
        vm.prank(admin);
        t.grantRole(role, organizer);
        uint64 doorsOpen = uint64(block.timestamp + 1 days);
        vm.prank(organizer);
        ev = t.createEvent(CAPACITY, QUOTA, 150_000, 2, doorsOpen, doorsOpen + 6 hours);
        vm.prank(organizer);
        t.setGate(ev, gate, 1, true);
        h = new Handler(t, ev, minter, gate, doorsOpen);
        targetContract(address(h));
    }

    function _event() internal view returns (uint32 capacity, uint32 quota, uint32 pub, uint32 inv) {
        (, capacity, quota, pub, inv,,,,,) = t.events(ev);
    }

    // #1 #2 #3
    function invariant_CapacityAndQuota() public view {
        (uint32 capacity, uint32 quota, uint32 pub, uint32 inv) = _event();
        assertEq(capacity, CAPACITY);
        assertEq(quota, QUOTA, "kota degismemeli");
        assertLe(pub, capacity - quota);
        assertLe(inv, quota);
        assertEq(t.tokenCount(), uint256(pub) + inv);
    }

    // #4: heldBy sayaci gercek biletlerle tutarli ve limit asilmiyor
    function invariant_HeldByMatchesTickets() public view {
        uint256 n = t.tokenCount();
        for (uint256 i = 0; i < 5; i++) {
            bytes32 hid = h.holder(i);
            uint256 count;
            for (uint256 id = 1; id <= n; id++) {
                (, bytes32 holder,,,,,) = t.tickets(id);
                if (holder == hid) count++;
            }
            assertEq(t.heldBy(ev, hid), count, "heldBy tutarsiz");
            assertLe(count, t.MAX_HELD_PER_PERSON());
            assertLe(t.purchasedBy(ev, hid), 2);
        }
    }

    // #5 #7 #11: kullanilan bilet havuzda olamaz, havuzda olmayanin rezervasyonu olamaz,
    // bilet sahibinin holderId'si biletin holderId'sine esit (kapida dogru fotograf)
    function invariant_TicketStateConsistency() public view {
        uint256 n = t.tokenCount();
        for (uint256 id = 1; id <= n; id++) {
            (, bytes32 holder,, bool used, bool listed, address reservedFor,) = t.tickets(id);
            if (!listed) assertEq(reservedFor, address(0), "listed=false iken rezervasyon var");
            if (used) assertFalse(listed, "kullanilmis bilet havuzda");
            assertEq(t.holderIdOf(t.ownerOf(id)), holder, "sahip ve holderId uyusmuyor");
            if (reservedFor != address(0)) assertTrue(reservedFor != t.ownerOf(id), "satici kendi biletini ayirdi");
        }
    }

    function invariant_zz_CoverageLog() public view {
        console.log("basarili: mint", h.ok("mint"), "list", h.ok("list"));
        console.log("basarili: resale", h.ok("resale"), "expire", h.ok("expire"));
        console.log("basarili: redeem", h.ok("redeem"));
    }

    // #6: sahiplik yalnizca basim ve completeResale ile degisir
    function invariant_OwnershipOnlyViaResale() public view {
        assertEq(h.ghostOwnerViolations(), 0, "serbest aktarim basarili oldu");
        uint256 n = t.tokenCount();
        for (uint256 id = 1; id <= n; id++) {
            assertEq(t.ownerOf(id), h.ghostOwner(id), "beklenmeyen sahiplik degisimi");
        }
    }
}
