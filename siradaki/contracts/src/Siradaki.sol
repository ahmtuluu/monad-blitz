// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";

interface IKayitMasasi {
    function registered(address user) external view returns (bool);
}

/// @title Siradaki - satici aliciyi secemez, fiyati degistiremez
/// @notice Gidemeyen bileti kontrata birakir. Kontrat bileti ayni fiyattan yeni sahibine verir,
///         parayi ayni islemde birakana gonderir.
///         - Sirada 3+ kisi varsa ve bekleyen iade yoksa: bilet ANINDA siranin basina gecer.
///         - Aksi halde bilet havuza girer; ilk alici gelince 100 blokluk sayac baslar, sonra kura.
///         Tasarim: SIRADAKI_BILET_TEKNIK_v4.md
contract Siradaki is ERC721, Ownable {
    using SafeERC20 for IERC20;

    // ------------------------------------------------------------------ sabitler
    uint64 public constant WINDOW_BLOCKS = 60; // kapi kodu omru: ~18 sn @ 300 ms
    uint64 public constant DRAW_WINDOW = 100; // kura duyurusu: ~30 sn @ 300 ms
    uint256 public constant INSTANT_MIN_QUEUE = 3;

    enum Status {
        None,
        Sale,
        Open,
        Ended,
        Cancelled
    }

    // Alanlar 32 baytlik slotlara paketli (Monad'da soguk depolama pahali).
    struct Event {
        address organizer; // slot 0
        uint32 capacity;
        uint32 quota;
        uint32 publicMinted;
        uint32 inviteMinted; // slot 1
        Status status;
        bool withdrawn;
        uint64 doorsBy; // bu zamana kadar kapi acilmazsa herkes iptal edebilir
        uint128 price; // tTRY, degismez
        uint128 revenue; // slot 2: cekilmemis birincil satis geliri
        uint64 drawBlock; // 0 = kura kurulu degil
        uint32 poolCount; // havuzdaki iade sayisi
        string name;
    }

    struct Ticket {
        uint64 eventId;
        bool invite;
        bool used;
        bool returned;
        bool refunded;
    }

    IERC20 public immutable money;
    IKayitMasasi public immutable masa;

    uint256 public eventCount;
    uint256 public ticketCount;
    mapping(uint256 => Event) internal _events;
    mapping(uint256 => Ticket) public tickets;
    mapping(uint256 => mapping(address => uint256)) public ticketOf; // eventId => kisi => tokenId
    mapping(address => bool) public isOrganizer;
    mapping(uint256 => mapping(address => bool)) public isGate;

    // Sira: FIFO icin cift yonlu bagli liste + kura icin O(1) rastgele erisim dizisi
    mapping(uint256 => address) internal _head;
    mapping(uint256 => address) internal _tail;
    mapping(uint256 => mapping(address => address)) internal _next;
    mapping(uint256 => mapping(address => address)) internal _prev;
    mapping(uint256 => address[]) internal _cand;
    mapping(uint256 => mapping(address => uint256)) internal _candIdx; // index + 1

    // Havuz: iade edilen biletler (FIFO, iptal edilenler tembel silinir)
    mapping(uint256 => uint256[]) internal _pool;
    mapping(uint256 => uint256) internal _poolHead;

    bool private _internalTransfer;

    // ------------------------------------------------------------------ olaylar
    event OrganizerSet(address indexed who, bool allowed);
    event EventCreated(uint256 indexed eventId, address indexed organizer, string name, uint32 capacity, uint32 quota, uint128 price, uint64 doorsBy);
    event Bought(uint256 indexed eventId, uint256 indexed tokenId, address indexed buyer, uint128 price);
    event Invited(uint256 indexed eventId, uint256 indexed tokenId, address indexed to);
    event QueueJoined(uint256 indexed eventId, address indexed user, uint256 queueLength);
    event QueueLeft(uint256 indexed eventId, address indexed user, uint256 queueLength);
    event Returned(uint256 indexed eventId, uint256 indexed tokenId, address indexed seller);
    event ReturnCancelled(uint256 indexed eventId, uint256 indexed tokenId);
    event DrawScheduled(uint256 indexed eventId, uint64 drawBlock);
    event DrawRescheduled(uint256 indexed eventId, uint64 drawBlock);
    event Drawn(uint256 indexed eventId, uint256 indexed tokenId, address indexed winner, uint64 drawBlock, uint256 candidates);
    event Swapped(uint256 indexed eventId, uint256 indexed tokenId, address seller, address indexed buyer, uint128 price, bool instant);
    event GateSet(uint256 indexed eventId, address indexed gate, bool allowed);
    event DoorsOpened(uint256 indexed eventId);
    event EventEnded(uint256 indexed eventId);
    event EventCancelled(uint256 indexed eventId, address by);
    event Withdrawn(uint256 indexed eventId, uint128 amount);
    event Refunded(uint256 indexed eventId, uint256 indexed tokenId, address indexed to, uint128 amount);
    event Redeemed(uint256 indexed eventId, uint256 indexed tokenId, address indexed holder, address gate);

    // ------------------------------------------------------------------ hatalar
    error TransferDisabled();
    error NotOrganizer();
    error NotEventOrganizer();
    error UnknownEvent();
    error BadParams();
    error SalesClosed();
    error NotRegistered();
    error HasTicket();
    error InQueue();
    error NotInQueue();
    error SoldOut();
    error QuotaFull();
    error NotOwner();
    error InviteNotReturnable();
    error AlreadyReturned();
    error NotReturned();
    error DrawPending();
    error DrawNotDue();
    error WrongStatus();
    error AlreadyWithdrawn();
    error CannotCancel();
    error AlreadyRefunded();
    error AlreadyUsed();
    error StaleCode();
    error FutureCode();
    error BadGateSig();

    constructor(address owner_, IERC20 money_, IKayitMasasi masa_) ERC721("Siradaki Bilet", "SIRA") Ownable(owner_) {
        money = money_;
        masa = masa_;
    }

    // ================================================================== yonetim
    function setOrganizer(address who, bool allowed) external onlyOwner {
        isOrganizer[who] = allowed;
        emit OrganizerSet(who, allowed);
    }

    // ================================================================== organizator
    function createEvent(string calldata name, uint32 capacity, uint32 quota, uint128 price, uint64 doorsBy)
        external
        returns (uint256 eventId)
    {
        if (!isOrganizer[msg.sender]) revert NotOrganizer();
        if (capacity == 0 || quota > capacity || price == 0 || doorsBy <= block.timestamp) revert BadParams();
        eventId = ++eventCount;
        Event storage e = _events[eventId];
        e.organizer = msg.sender;
        e.capacity = capacity;
        e.quota = quota;
        e.price = price;
        e.doorsBy = doorsBy;
        e.status = Status.Sale;
        e.name = name;
        emit EventCreated(eventId, msg.sender, name, capacity, quota, price, doorsBy);
    }

    function invite(uint256 eventId, address to) external returns (uint256 tokenId) {
        Event storage e = _organizerEvent(eventId);
        if (e.status != Status.Sale) revert SalesClosed();
        if (e.inviteMinted >= e.quota) revert QuotaFull();
        _requireFree(eventId, to);
        e.inviteMinted++;
        tokenId = _mintTicket(eventId, to, true);
        emit Invited(eventId, tokenId, to);
    }

    function setGate(uint256 eventId, address gate, bool allowed) external {
        _organizerEvent(eventId);
        isGate[eventId][gate] = allowed;
        emit GateSet(eventId, gate, allowed);
    }

    function openDoors(uint256 eventId) external {
        Event storage e = _organizerEvent(eventId);
        if (e.status != Status.Sale) revert WrongStatus();
        _drawIfDue(eventId); // zamani gelmis kura once cekilir
        e.status = Status.Open;
        e.drawBlock = 0; // kapilar acildiktan sonra kura yok; siradakiler leaveQueue ile parasini alir
        emit DoorsOpened(eventId);
    }

    function endEvent(uint256 eventId) external {
        Event storage e = _organizerEvent(eventId);
        if (e.status != Status.Open) revert WrongStatus();
        e.status = Status.Ended;
        emit EventEnded(eventId);
    }

    /// @notice Birincil satis geliri bir kez cekilir (kapilar acildiktan sonra).
    function withdraw(uint256 eventId) external {
        Event storage e = _organizerEvent(eventId);
        if (e.status != Status.Open && e.status != Status.Ended) revert WrongStatus();
        if (e.withdrawn) revert AlreadyWithdrawn();
        uint128 amount = e.revenue;
        e.revenue = 0;
        e.withdrawn = true;
        money.safeTransfer(e.organizer, amount);
        emit Withdrawn(eventId, amount);
    }

    /// @notice Organizator satis doneminde iptal edebilir. doorsBy gecmis ve kapi acilmamissa HERKES iptal edebilir.
    function cancelEvent(uint256 eventId) external {
        Event storage e = _event(eventId);
        if (e.status != Status.Sale) revert WrongStatus();
        if (msg.sender != e.organizer && block.timestamp <= e.doorsBy) revert CannotCancel();
        e.status = Status.Cancelled;
        e.drawBlock = 0;
        emit EventCancelled(eventId, msg.sender);
    }

    // ================================================================== katilimci
    function buy(uint256 eventId) external returns (uint256 tokenId) {
        Event storage e = _event(eventId);
        if (e.status != Status.Sale) revert SalesClosed();
        if (!masa.registered(msg.sender)) revert NotRegistered();
        _requireFree(eventId, msg.sender);
        if (e.publicMinted >= e.capacity - e.quota) revert SoldOut();
        e.publicMinted++;
        e.revenue += e.price;
        money.safeTransferFrom(msg.sender, address(this), e.price);
        tokenId = _mintTicket(eventId, msg.sender, false);
        emit Bought(eventId, tokenId, msg.sender, e.price);
    }

    /// @notice Siraya girer ve bilet fiyatini kilitler. Zamani gelen kura once ESKI listeyle cekilir.
    function joinQueue(uint256 eventId) external {
        Event storage e = _event(eventId);
        _drawIfDue(eventId);
        if (e.status != Status.Sale) revert SalesClosed();
        if (!masa.registered(msg.sender)) revert NotRegistered();
        _requireFree(eventId, msg.sender);
        money.safeTransferFrom(msg.sender, address(this), e.price);
        _push(eventId, msg.sender);
        emit QueueJoined(eventId, msg.sender, _cand[eventId].length);
        _scheduleIfNeeded(eventId);
    }

    /// @notice Siradan cikar, kilitli para geri doner. Her asamada calisir.
    ///         Zamani gelen kura once cekilir; cikmak isteyen kazanirsa bileti alir ve islem basariyla biter.
    function leaveQueue(uint256 eventId) external {
        Event storage e = _event(eventId);
        _drawIfDue(eventId);
        if (_candIdx[eventId][msg.sender] == 0) {
            if (ticketOf[eventId][msg.sender] != 0) return; // kurayi kazandi
            revert NotInQueue();
        }
        _remove(eventId, msg.sender);
        if (_cand[eventId].length == 0) e.drawBlock = 0;
        money.safeTransfer(msg.sender, e.price);
        emit QueueLeft(eventId, msg.sender, _cand[eventId].length);
    }

    function returnTicket(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        if (_ownerOf(tokenId) != msg.sender) revert NotOwner();
        if (t.invite) revert InviteNotReturnable();
        if (t.returned) revert AlreadyReturned();
        uint256 eventId = t.eventId;
        Event storage e = _events[eventId];
        if (e.status != Status.Sale) revert SalesClosed();
        _drawIfDue(eventId);

        if (_cand[eventId].length >= INSTANT_MIN_QUEUE && e.poolCount == 0) {
            // Kalabalik sira ve bekleyen iade yok: AYNI ISLEMDE siranin basina
            _swap(eventId, tokenId, _head[eventId], true);
            return;
        }
        t.returned = true;
        e.poolCount++;
        _pool[eventId].push(tokenId);
        emit Returned(eventId, tokenId, msg.sender);
        _scheduleIfNeeded(eventId);
    }

    /// @notice Iadeden vazgecer. Alici varken (kura kuruluyken) vazgecilemez.
    function cancelReturn(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        if (_ownerOf(tokenId) != msg.sender) revert NotOwner();
        if (!t.returned) revert NotReturned();
        uint256 eventId = t.eventId;
        Event storage e = _events[eventId];
        if (e.status == Status.Sale && _cand[eventId].length > 0) revert DrawPending();
        t.returned = false;
        e.poolCount--;
        emit ReturnCancelled(eventId, tokenId);
    }

    /// @notice Zamani gelen kurayi ceker. HERKES cagirabilir.
    function draw(uint256 eventId) external {
        Event storage e = _event(eventId);
        if (e.status != Status.Sale || e.drawBlock == 0 || block.number <= e.drawBlock) revert DrawNotDue();
        _executeDraw(eventId);
    }

    /// @notice Etkinlik iptal edildiyse bilet sahibi odedigi fiyati geri alir (davetiyeler haric).
    function claimRefund(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        if (_ownerOf(tokenId) != msg.sender) revert NotOwner();
        Event storage e = _events[t.eventId];
        if (e.status != Status.Cancelled) revert WrongStatus();
        if (t.invite) revert InviteNotReturnable();
        if (t.refunded) revert AlreadyRefunded();
        t.refunded = true;
        e.revenue -= e.price;
        money.safeTransfer(msg.sender, e.price);
        emit Refunded(t.eventId, tokenId, msg.sender, e.price);
    }

    /// @notice Kapida giris. Kapi cihazi (eventId, signedBlock) imzali bir QR gosterir; kod en cok 60 blok gecerlidir.
    function redeem(uint256 tokenId, uint64 signedBlock, bytes calldata sig) external {
        Ticket storage t = tickets[tokenId];
        if (_ownerOf(tokenId) != msg.sender) revert NotOwner();
        uint256 eventId = t.eventId;
        if (_events[eventId].status != Status.Open) revert WrongStatus();
        if (t.used) revert AlreadyUsed();
        if (signedBlock > block.number) revert FutureCode();
        if (block.number - signedBlock > WINDOW_BLOCKS) revert StaleCode();
        address gate = ECDSA.recover(MessageHashUtils.toEthSignedMessageHash(gateDigest(eventId, signedBlock)), sig);
        if (!isGate[eventId][gate]) revert BadGateSig();
        t.used = true;
        emit Redeemed(eventId, tokenId, msg.sender, gate);
    }

    // ================================================================== okuma
    function gateDigest(uint256 eventId, uint64 signedBlock) public view returns (bytes32) {
        return keccak256(abi.encode(address(this), block.chainid, eventId, signedBlock));
    }

    function getEvent(uint256 eventId) external view returns (Event memory) {
        return _events[eventId];
    }

    function queueLength(uint256 eventId) external view returns (uint256) {
        return _cand[eventId].length;
    }

    function inQueue(uint256 eventId, address user) public view returns (bool) {
        return _candIdx[eventId][user] != 0;
    }

    /// @notice Sira, bastan sona (FIFO).
    function queue(uint256 eventId) external view returns (address[] memory list) {
        list = new address[](_cand[eventId].length);
        address cur = _head[eventId];
        for (uint256 i = 0; cur != address(0); i++) {
            list[i] = cur;
            cur = _next[eventId][cur];
        }
    }

    /// @notice Havuzdaki gecerli iadeler.
    function pool(uint256 eventId) external view returns (uint256[] memory list) {
        uint256[] storage p = _pool[eventId];
        list = new uint256[](_events[eventId].poolCount);
        uint256 n;
        for (uint256 i = _poolHead[eventId]; i < p.length && n < list.length; i++) {
            Ticket storage t = tickets[p[i]];
            if (!t.returned) continue;
            bool dup;
            for (uint256 j = 0; j < n; j++) if (list[j] == p[i]) dup = true;
            if (!dup) list[n++] = p[i];
        }
    }

    // ================================================================== aktarim yasagi
    function approve(address, uint256) public pure override {
        revert TransferDisabled();
    }

    function setApprovalForAll(address, bool) public pure override {
        revert TransferDisabled();
    }

    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        address from = _ownerOf(tokenId);
        if (from != address(0) && !_internalTransfer) revert TransferDisabled();
        return super._update(to, tokenId, auth);
    }

    // ================================================================== dahili
    function _event(uint256 eventId) internal view returns (Event storage e) {
        e = _events[eventId];
        if (e.status == Status.None) revert UnknownEvent();
    }

    function _organizerEvent(uint256 eventId) internal view returns (Event storage e) {
        e = _event(eventId);
        if (msg.sender != e.organizer) revert NotEventOrganizer();
    }

    function _requireFree(uint256 eventId, address who) internal view {
        if (ticketOf[eventId][who] != 0) revert HasTicket();
        if (_candIdx[eventId][who] != 0) revert InQueue();
    }

    function _mintTicket(uint256 eventId, address to, bool isInvite) internal returns (uint256 tokenId) {
        tokenId = ++ticketCount;
        tickets[tokenId] = Ticket({eventId: uint64(eventId), invite: isInvite, used: false, returned: false, refunded: false});
        ticketOf[eventId][to] = tokenId;
        _mint(to, tokenId);
    }

    /// Kura ancak ve her zaman: satista, havuzda iade VE sirada alici varken kuruludur.
    function _scheduleIfNeeded(uint256 eventId) internal {
        Event storage e = _events[eventId];
        if (e.status == Status.Sale && e.drawBlock == 0 && e.poolCount > 0 && _cand[eventId].length > 0) {
            e.drawBlock = uint64(block.number) + DRAW_WINDOW;
            emit DrawScheduled(eventId, e.drawBlock);
        }
    }

    function _drawIfDue(uint256 eventId) internal {
        Event storage e = _events[eventId];
        if (e.status == Status.Sale && e.drawBlock != 0 && block.number > e.drawBlock) _executeDraw(eventId);
    }

    function _executeDraw(uint256 eventId) internal {
        Event storage e = _events[eventId];
        uint64 db = e.drawBlock;
        bytes32 h = blockhash(db);
        if (h == bytes32(0)) {
            // 256 bloktan eski: kimse cekmedi, yeni kura kurulur
            e.drawBlock = uint64(block.number) + DRAW_WINDOW;
            emit DrawRescheduled(eventId, e.drawBlock);
            return;
        }
        address[] storage c = _cand[eventId];
        uint256 n = c.length;
        address winner = c[uint256(keccak256(abi.encode(h, eventId, db))) % n];
        uint256 tokenId = _popPool(eventId);
        e.drawBlock = 0;
        _swap(eventId, tokenId, winner, false);
        emit Drawn(eventId, tokenId, winner, db, n);
        _scheduleIfNeeded(eventId);
    }

    function _popPool(uint256 eventId) internal returns (uint256 tokenId) {
        uint256[] storage p = _pool[eventId];
        uint256 i = _poolHead[eventId];
        while (!tickets[p[i]].returned) i++; // iptal edilmis/kullanilmis kayitlari atla
        tokenId = p[i];
        _poolHead[eventId] = i + 1;
    }

    /// Bilet ve para tek islemde: alicinin kilitli parasi saticiya gider.
    function _swap(uint256 eventId, uint256 tokenId, address buyer, bool instant) internal {
        Event storage e = _events[eventId];
        Ticket storage t = tickets[tokenId];
        address seller = _ownerOf(tokenId);
        if (t.returned) {
            t.returned = false;
            e.poolCount--;
        }
        _remove(eventId, buyer);
        ticketOf[eventId][seller] = 0;
        ticketOf[eventId][buyer] = tokenId;
        _internalTransfer = true;
        _transfer(seller, buyer, tokenId);
        _internalTransfer = false;
        money.safeTransfer(seller, e.price);
        emit Swapped(eventId, tokenId, seller, buyer, e.price, instant);
    }

    function _push(uint256 eventId, address user) internal {
        address tail = _tail[eventId];
        if (tail == address(0)) _head[eventId] = user;
        else _next[eventId][tail] = user;
        _prev[eventId][user] = tail;
        _tail[eventId] = user;
        _cand[eventId].push(user);
        _candIdx[eventId][user] = _cand[eventId].length;
    }

    function _remove(uint256 eventId, address user) internal {
        address p = _prev[eventId][user];
        address n = _next[eventId][user];
        if (p == address(0)) _head[eventId] = n;
        else _next[eventId][p] = n;
        if (n == address(0)) _tail[eventId] = p;
        else _prev[eventId][n] = p;
        delete _prev[eventId][user];
        delete _next[eventId][user];

        address[] storage c = _cand[eventId];
        uint256 idx = _candIdx[eventId][user] - 1;
        address last = c[c.length - 1];
        c[idx] = last;
        _candIdx[eventId][last] = idx + 1;
        c.pop();
        delete _candIdx[eventId][user];
    }
}
