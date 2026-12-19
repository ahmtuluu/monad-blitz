// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {Siradaki} from "../src/Siradaki.sol";
import {SiradakiBase} from "./Base.t.sol";

/// Rastgele islem dizileri: alim, siraya girme/cikma, iade, iadeden vazgecme, kura, blok ilerletme,
/// aktarim denemesi, kapilar, iptal, iade talebi, gelir cekme.
contract Handler is Test {
    Siradaki public s;
    uint256 public ev;
    address public org;
    address[] public actors;
    uint256 public transferSuccesses;
    mapping(bytes32 => uint256) public ok;

    constructor(Siradaki s_, uint256 ev_, address org_, address[] memory actors_) {
        s = s_;
        ev = ev_;
        org = org_;
        actors = actors_;
    }

    function _a(uint256 i) internal view returns (address) {
        return actors[bound(i, 0, actors.length - 1)];
    }

    function buy(uint256 i) external {
        vm.prank(_a(i));
        try s.buy(ev) { ok["buy"]++; } catch {}
    }

    function join(uint256 i) external {
        vm.prank(_a(i));
        try s.joinQueue(ev) { ok["join"]++; } catch {}
    }

    function leave(uint256 i) external {
        vm.prank(_a(i));
        try s.leaveQueue(ev) { ok["leave"]++; } catch {}
    }

    function ret(uint256 i) external {
        address a = _a(i);
        uint256 id = s.ticketOf(ev, a);
        if (id == 0) return;
        vm.prank(a);
        try s.returnTicket(id) { ok["return"]++; } catch {}
    }

    function cancelRet(uint256 i) external {
        address a = _a(i);
        uint256 id = s.ticketOf(ev, a);
        if (id == 0) return;
        vm.prank(a);
        try s.cancelReturn(id) { ok["cancelReturn"]++; } catch {}
    }

    function roll(uint256 n) external {
        vm.roll(block.number + bound(n, 1, 150));
        uint64 db = s.getEvent(ev).drawBlock;
        if (db != 0 && block.number > db && block.number - db <= 256) vm.setBlockhash(db, keccak256(abi.encode(db, n)));
    }

    function draw() external {
        try s.draw(ev) { ok["draw"]++; } catch {}
    }

    function tryTransfer(uint256 i, uint256 j) external {
        address a = _a(i);
        uint256 id = s.ticketOf(ev, a);
        if (id == 0) return;
        vm.prank(a);
        try s.transferFrom(a, _a(j), id) { transferSuccesses++; } catch {}
    }

    function invite(uint256 i) external {
        vm.prank(org);
        try s.invite(ev, _a(i)) { ok["invite"]++; } catch {}
    }

    /// Nadir olaylar: kapilari acma, iptal, gelir cekme, iade talebi
    function rare(uint256 kind, uint256 i) external {
        kind = bound(kind, 0, 299); // acma ve iptal nadir: dizilerin cogu satis doneminde gecsin
        if (kind == 0) {
            vm.prank(org);
            try s.openDoors(ev) { ok["open"]++; } catch {}
        } else if (kind == 1) {
            vm.prank(org);
            try s.cancelEvent(ev) { ok["cancel"]++; } catch {}
        } else if (kind == 2) {
            vm.prank(org);
            try s.withdraw(ev) { ok["withdraw"]++; } catch {}
        } else if (kind < 60) {
            address a = _a(i);
            uint256 id = s.ticketOf(ev, a);
            if (id == 0) return;
            vm.prank(a);
            try s.claimRefund(id) { ok["refund"]++; } catch {}
        }
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }
}

contract SiradakiInvariants is SiradakiBase {
    Handler h;
    uint32 cap0;
    uint32 quota0;
    uint128 price0;

    function setUp() public override {
        super.setUp();
        vm.prank(org);
        ev = s.createEvent("invariant", 6, 2, PRICE, doorsBy);
        Siradaki.Event memory e = s.getEvent(ev);
        (cap0, quota0, price0) = (e.capacity, e.quota, e.price);
        address[] memory a = new address[](8);
        for (uint256 i = 0; i < 8; i++) a[i] = users[i];
        h = new Handler(s, ev, org, a);
        targetContract(address(h));
    }

    // 1. Kapasite ve kota; kota ve fiyat degismez
    function invariant_CapacityQuotaPrice() public view {
        Siradaki.Event memory e = s.getEvent(ev);
        assertEq(e.capacity, cap0);
        assertEq(e.quota, quota0, "kota degismemeli");
        assertEq(e.price, price0, "fiyat degismemeli");
        assertLe(e.publicMinted, e.capacity - e.quota);
        assertLe(e.inviteMinted, e.quota);
    }

    // 2. Kisi basi en cok bir bilet; biletli kisi sirada olamaz; ticketOf ile ownerOf tutarli
    function invariant_OneTicketNotInQueue() public view {
        for (uint256 i = 0; i < 8; i++) {
            address a = users[i];
            uint256 id = s.ticketOf(ev, a);
            if (id != 0) {
                assertEq(s.ownerOf(id), a, "ticketOf tutarsiz");
                assertFalse(s.inQueue(ev, a), "biletli kisi sirada");
            }
            uint256 held;
            for (uint256 t = 1; t <= s.ticketCount(); t++) {
                (uint64 te,,,,) = s.tickets(t);
                if (te == ev && s.ownerOf(t) == a) held++;
            }
            assertLe(held, 1, "kisi basi birden fazla bilet");
        }
        assertEq(h.transferSuccesses(), 0, "serbest aktarim basarili oldu");
    }

    // 3. Kasa: kontrattaki tTRY = cekilmemis gelir + siradakilerin kilitli parasi
    function invariant_Vault() public view {
        Siradaki.Event memory e = s.getEvent(ev);
        assertEq(tl.balanceOf(address(s)), uint256(e.revenue) + uint256(e.price) * s.queueLength(ev), "kasa denkligi");
    }

    // 4. Kura ancak ve her zaman: satista hem iade hem alici varken kuruludur
    function invariant_DrawInstalledIff() public view {
        Siradaki.Event memory e = s.getEvent(ev);
        bool should = e.status == Siradaki.Status.Sale && e.poolCount > 0 && s.queueLength(ev) > 0;
        assertEq(e.drawBlock != 0, should, "kura kurulumu");
    }

    // poolCount, iade isaretli bilet sayisina esit
    function invariant_PoolCount() public view {
        uint256 n;
        for (uint256 t = 1; t <= s.ticketCount(); t++) {
            (uint64 te,,, bool returned,) = s.tickets(t);
            if (te == ev && returned) n++;
        }
        assertEq(s.getEvent(ev).poolCount, n);
    }

    function invariant_zz_Coverage() public view {
        console.log("buy", h.ok("buy"), "join", h.ok("join"));
        console.log("return", h.ok("return"), "draw", h.ok("draw"));
        console.log("leave", h.ok("leave"), "cancelReturn", h.ok("cancelReturn"));
        console.log("open", h.ok("open"), "refund", h.ok("refund"));
    }
}
