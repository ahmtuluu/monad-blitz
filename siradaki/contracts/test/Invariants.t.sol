// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Siradaki} from "../src/Siradaki.sol";
import {TestTRY} from "../src/TestTRY.sol";

/// Iki etkinlikte rastgele islemler yapar. Iki etkinlik, birinin parasinin digerine karismasini yakalar.
contract Handler is Test {
    Siradaki public s;
    TestTRY public tl;
    address public organizer;
    address public gate;
    uint256 public constant N = 7;
    address[N] public actors;
    mapping(uint256 => address) public ghostOwner;
    uint256 public violations;
    uint64 slot;
    mapping(bytes32 => uint256) public ok;

    constructor(Siradaki s_, address organizer_, address gate_, address[N] memory actors_) {
        s = s_;
        tl = s_.tTRY();
        organizer = organizer_;
        gate = gate_;
        actors = actors_;
    }

    function _ev(uint256 x) internal pure returns (uint256) {
        return x % 2 + 1;
    }

    function _phase(uint256 ev) internal view returns (Siradaki.Phase p) {
        (,,,,,, p,) = s.events(ev);
    }

    function _price(uint256 ev) internal view returns (uint256 p) {
        (,,,,, p,,) = s.events(ev);
    }

    function buy(uint256 who, uint256 e) external {
        address a = actors[who % N];
        vm.prank(a);
        try s.buy(_ev(e)) returns (uint256 id) {
            ghostOwner[id] = a;
            ok["buy"]++;
        } catch {}
    }

    function invite(uint256 who, uint256 e) external {
        address a = actors[who % N];
        vm.prank(organizer);
        try s.invite(_ev(e), a) returns (uint256 id) {
            ghostOwner[id] = a;
            ok["invite"]++;
        } catch {}
    }

    function join(uint256 who, uint256 e) external {
        address a = actors[who % N];
        uint256 ev = _ev(e);
        uint256[] memory pool = s.poolOf(ev);
        address seller = pool.length > 0 ? s.ownerOf(pool[0]) : address(0);
        uint256 before = tl.balanceOf(seller);
        uint256 mine = tl.balanceOf(a);
        vm.prank(a);
        try s.joinQueue(ev) {
            if (mine - tl.balanceOf(a) != _price(ev)) violations++;
            if (seller != address(0)) {
                if (tl.balanceOf(seller) - before != _price(ev)) violations++;
                ghostOwner[pool[0]] = a;
                ok["swapJoin"]++;
            } else {
                ok["join"]++;
            }
        } catch {}
    }

    function leave(uint256 who, uint256 e) external {
        address a = actors[who % N];
        uint256 before = tl.balanceOf(a);
        bool queued = s.inQueue(_ev(e), a);
        vm.prank(a);
        try s.leaveQueue(_ev(e)) {
            if (!queued || tl.balanceOf(a) - before != _price(_ev(e))) violations++;
            ok["leave"]++;
        } catch {
            if (queued) violations++; // siradaki kisi her asamada cikabilmeli
        }
    }

    function giveBack(uint256 who, uint256 e) external {
        address a = actors[who % N];
        uint256 ev = _ev(e);
        uint256 id = s.ticketOf(ev, a);
        address[] memory q = s.queueOf(ev);
        uint256 before = tl.balanceOf(a);
        vm.prank(a);
        try s.returnTicket(id) {
            if (q.length > 0) {
                if (tl.balanceOf(a) - before != _price(ev)) violations++;
                ghostOwner[id] = q[0];
                ok["swapReturn"]++;
            } else {
                ok["pool"]++;
            }
        } catch {}
    }

    function cancel(uint256 who, uint256 e) external {
        address a = actors[who % N];
        uint256 id = s.ticketOf(_ev(e), a);
        vm.prank(a);
        try s.cancelReturn(id) { ok["cancel"]++; } catch {}
    }

    function tryTransfer(uint256 who, uint256 to, uint256 e) external {
        address a = actors[who % N];
        uint256 id = s.ticketOf(_ev(e), a);
        if (id == 0) return;
        vm.prank(a);
        try s.transferFrom(a, actors[to % N], id) { violations++; } catch {}
    }

    function redeem(uint256 who, uint256 e, bytes8 code) external {
        address a = actors[who % N];
        uint256 ev = _ev(e);
        uint256 id = s.ticketOf(ev, a);
        uint64 n = ++slot;
        vm.prank(gate);
        try s.setChallenge(ev, 1, n, keccak256(abi.encode(ev, uint32(1), n, code))) {} catch { return; }
        vm.prank(a);
        try s.redeem(id, 1, n, code) { ok["redeem"]++; } catch {}
    }

    /// Asama nadiren ilerler, yoksa dizilerin cogu satis disinda gecer.
    function advance(uint256 e, uint256 dice) external {
        uint256 ev = _ev(e);
        Siradaki.Phase p = _phase(ev);
        if (p == Siradaki.Phase.SALE && dice % 6 != 0) return;
        vm.startPrank(organizer);
        if (p == Siradaki.Phase.SALE) s.openDoors(ev);
        else if (p == Siradaki.Phase.DOORS) s.endEvent(ev);
        else try s.withdraw(ev) { ok["withdraw"]++; } catch {}
        vm.stopPrank();
    }
}

contract SiradakiInvariants is Test {
    Siradaki s;
    TestTRY tl;
    Handler h;
    uint256 constant N = 7;
    uint32[3] CAP = [uint32(0), 4, 3];
    uint32[3] QUOTA = [uint32(0), 1, 0];
    uint128[3] PRICE = [uint128(0), 150_000, 70_001];

    function setUp() public {
        address registrar = makeAddr("registrar");
        address organizer = makeAddr("organizer");
        address gate = makeAddr("gate");
        s = new Siradaki(registrar, 30);
        tl = s.tTRY();
        vm.prank(registrar);
        s.onboard(organizer);
        address[N] memory actors;
        for (uint256 i = 0; i < N; i++) {
            actors[i] = makeAddr(string.concat("actor", vm.toString(i)));
            vm.prank(registrar);
            s.onboard(actors[i]);
            vm.prank(actors[i]);
            tl.approve(address(s), type(uint256).max);
        }
        for (uint256 ev = 1; ev <= 2; ev++) {
            vm.startPrank(organizer);
            s.createEvent(CAP[ev], QUOTA[ev], PRICE[ev]);
            s.setGate(ev, gate, true);
            vm.stopPrank();
        }
        h = new Handler(s, organizer, gate, actors);
        targetContract(address(h));
    }

    /// 5.6/6: kasa = cekilmemis satis geliri + siradakilerin kilitli parasi
    function invariant_Solvency() public view {
        uint256 expected;
        for (uint256 ev = 1; ev <= 2; ev++) {
            (,,, uint32 pub,, uint128 price,, bool withdrawn) = s.events(ev);
            if (!withdrawn) expected += uint256(pub) * price;
            expected += s.queueOf(ev).length * price;
        }
        assertEq(tl.balanceOf(address(s)), expected);
    }

    /// 5.6/1 ve 2
    function invariant_CapacityQuotaPrice() public view {
        for (uint256 ev = 1; ev <= 2; ev++) {
            (, uint32 cap, uint32 quota, uint32 pub, uint32 inv, uint128 price,,) = s.events(ev);
            assertEq(cap, CAP[ev]);
            assertEq(quota, QUOTA[ev]);
            assertEq(price, PRICE[ev]);
            assertLe(pub, cap - quota);
            assertLe(inv, quota);
        }
    }

    /// 5.6/3 ve 4: kisi basi tek bilet, biletli kisi sirada degil, sahiplik yalnizca basim ve takasla degisir
    function invariant_Ownership() public view {
        uint256[3] memory held;
        for (uint256 id = 1; id <= s.tokenCount(); id++) {
            (uint256 ev,,,) = s.tickets(id);
            address owner = s.ownerOf(id);
            assertEq(owner, h.ghostOwner(id));
            assertEq(s.ticketOf(ev, owner), id);
            held[ev]++;
        }
        for (uint256 ev = 1; ev <= 2; ev++) {
            uint256 holders;
            for (uint256 i = 0; i < N; i++) {
                if (s.ticketOf(ev, h.actors(i)) == 0) continue;
                holders++;
                assertFalse(s.inQueue(ev, h.actors(i)));
            }
            assertEq(holders, held[ev]);
        }
    }

    /// 5.6/7 ve 8: satista sira ve havuz birlikte dolu olamaz, havuz kayitlari biletlerle tutarli
    function invariant_QueueAndPool() public view {
        for (uint256 ev = 1; ev <= 2; ev++) {
            (,,,,,, Siradaki.Phase phase,) = s.events(ev);
            uint256[] memory pool = s.poolOf(ev);
            if (phase == Siradaki.Phase.SALE) assertTrue(pool.length == 0 || s.queueOf(ev).length == 0);
            uint256 flagged;
            for (uint256 id = 1; id <= s.tokenCount(); id++) {
                (uint256 e, bool isInvite, bool used, bool inPool) = s.tickets(id);
                if (e != ev || !inPool) continue;
                flagged++;
                assertFalse(used);
                assertFalse(isInvite);
            }
            assertEq(pool.length, flagged);
        }
    }

    /// 5.6/5 ve serbest aktarim: handler'in gordugu ihlaller
    function invariant_NoViolations() public view {
        assertEq(h.violations(), 0);
    }

    function afterInvariant() public view {
        console.log("buy/join/leave", h.ok("buy"), h.ok("join"), h.ok("leave"));
        console.log("pool/cancel/invite", h.ok("pool"), h.ok("cancel"), h.ok("invite"));
        console.log("swapReturn/swapJoin", h.ok("swapReturn"), h.ok("swapJoin"));
        console.log("redeem/withdraw", h.ok("redeem"), h.ok("withdraw"));
    }
}
