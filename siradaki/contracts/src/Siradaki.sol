// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {LinkedList} from "./LinkedList.sol";
import {TestTRY} from "./TestTRY.sol";

/// @title Siradaki: satici aliciyi secemez, fiyati degistiremez.
/// @notice Gidemeyen bileti kontrata birakir. Kontrat bileti siradaki kisiye ayni fiyattan verir,
///         parayi ayni islemde iade edene gonderir.
/// @dev Tasarim: teknik dokuman v3, Bolum 5. Yukseltilemez ve yonetici fonksiyonu yoktur.
contract Siradaki is ERC721, ReentrancyGuard {
    using LinkedList for LinkedList.List;
    using SafeERC20 for TestTRY;

    enum Phase { NONE, SALE, DOORS, ENDED }

    struct Event {
        address organizer;
        uint32 capacity; // kota dahil
        uint32 organizerQuota; // olusturulduktan sonra degismez
        uint32 publicMinted;
        uint32 inviteMinted;
        uint128 price; // tTRY, 2 ondalik: 1.500 TL = 150000
        Phase phase;
        bool withdrawn;
    }

    struct Ticket {
        uint256 eventId;
        bool isInvite;
        bool used;
        bool inPool; // iade edildi, alici bekliyor
    }

    struct Challenge {
        bytes32 codeHash;
        uint64 setBlock;
    }

    /// Kayitta verilen test parasi: 5.000,00 tTRY.
    uint256 public constant ONBOARD_TTRY = 500_000;

    address public immutable REGISTRAR;
    uint64 public immutable WINDOW_BLOCKS;
    TestTRY public immutable tTRY;

    uint256 public eventCount;
    uint256 public tokenCount;

    mapping(address => bool) public approved;
    mapping(uint256 => Event) public events;
    mapping(uint256 => Ticket) public tickets;
    mapping(uint256 => mapping(address => uint256)) public ticketOf; // 0 = bilet yok
    mapping(uint256 => mapping(address => bool)) public isGate;
    mapping(uint256 => mapping(uint32 => mapping(uint64 => Challenge))) public challenges;

    mapping(uint256 => LinkedList.List) private _queue; // bekleyen kisiler
    mapping(uint256 => LinkedList.List) private _pool; // alici bekleyen biletler
    bool private _moving;

    event Onboarded(address indexed user);
    event EventCreated(uint256 indexed eventId, address indexed organizer, uint32 capacity, uint32 organizerQuota, uint128 price);
    event GateSet(uint256 indexed eventId, address indexed gate, bool allowed);
    event TicketBought(uint256 indexed eventId, uint256 indexed tokenId, address indexed buyer, uint256 price);
    event Invited(uint256 indexed eventId, uint256 indexed tokenId, address indexed to);
    event QueueJoined(uint256 indexed eventId, address indexed user);
    event QueueLeft(uint256 indexed eventId, address indexed user);
    event ReturnedToPool(uint256 indexed eventId, uint256 indexed tokenId, address indexed seller);
    event ReturnCancelled(uint256 indexed eventId, uint256 indexed tokenId, address indexed owner);
    event Swapped(uint256 indexed eventId, uint256 indexed tokenId, address seller, address buyer, uint256 price);
    event DoorsOpened(uint256 indexed eventId);
    event ChallengeSet(uint256 indexed eventId, uint32 indexed gateId, uint64 indexed slot, bytes32 codeHash);
    event TicketRedeemed(uint256 indexed eventId, uint256 indexed tokenId, address indexed user, uint32 gateId, uint64 slot);
    event EventEnded(uint256 indexed eventId);
    event Withdrawn(uint256 indexed eventId, address indexed organizer, uint256 amount);

    error TransferDisabled();
    error NotApproved();
    error AlreadyApproved();
    error NotRegistrar();
    error NotOrganizer();
    error NotOwner();
    error NotGate();
    error WrongPhase();
    error SoldOut();
    error NotSoldOut();
    error QuotaFull();
    error HasTicket();
    error AlreadyInQueue();
    error NotInQueue();
    error AlreadyInPool();
    error NotInPool();
    error InviteNotReturnable();
    error AlreadyUsed();
    error SlotTaken();
    error BadCode();
    error StaleCode();
    error AlreadyWithdrawn();
    error InvalidParams();

    modifier onlyOrganizer(uint256 eventId) {
        if (msg.sender != events[eventId].organizer) revert NotOrganizer();
        _;
    }

    modifier inPhase(uint256 eventId, Phase phase) {
        if (events[eventId].phase != phase) revert WrongPhase();
        _;
    }

    constructor(address registrar, uint64 windowBlocks) ERC721(unicode"Sıradaki", "SIRA") {
        if (registrar == address(0) || windowBlocks == 0) revert InvalidParams();
        REGISTRAR = registrar;
        WINDOW_BLOCKS = windowBlocks;
        tTRY = new TestTRY();
    }

    // ------------------------------------------------------------------ kayit

    function onboard(address user) external payable nonReentrant {
        if (msg.sender != REGISTRAR) revert NotRegistrar();
        if (user == address(0)) revert InvalidParams();
        if (approved[user]) revert AlreadyApproved();
        approved[user] = true;
        emit Onboarded(user);
        tTRY.mint(user, ONBOARD_TTRY);
        if (msg.value > 0) Address.sendValue(payable(user), msg.value);
    }

    // ------------------------------------------------------------------ organizator

    function createEvent(uint32 capacity, uint32 quota, uint128 price) external returns (uint256 eventId) {
        if (!approved[msg.sender]) revert NotApproved();
        if (capacity == 0 || quota > capacity || price == 0) revert InvalidParams();
        eventId = ++eventCount;
        Event storage e = events[eventId];
        e.organizer = msg.sender;
        e.capacity = capacity;
        e.organizerQuota = quota;
        e.price = price;
        e.phase = Phase.SALE;
        emit EventCreated(eventId, msg.sender, capacity, quota, price);
    }

    function setGate(uint256 eventId, address gate, bool allowed) external onlyOrganizer(eventId) {
        isGate[eventId][gate] = allowed;
        emit GateSet(eventId, gate, allowed);
    }

    function invite(uint256 eventId, address to)
        external
        onlyOrganizer(eventId)
        inPhase(eventId, Phase.SALE)
        returns (uint256 tokenId)
    {
        _requireCanHold(eventId, to);
        Event storage e = events[eventId];
        if (e.inviteMinted >= e.organizerQuota) revert QuotaFull();
        e.inviteMinted++;
        tokenId = _issue(eventId, to, true);
        emit Invited(eventId, tokenId, to);
    }

    function openDoors(uint256 eventId) external onlyOrganizer(eventId) inPhase(eventId, Phase.SALE) {
        events[eventId].phase = Phase.DOORS;
        emit DoorsOpened(eventId);
    }

    function endEvent(uint256 eventId) external onlyOrganizer(eventId) inPhase(eventId, Phase.DOORS) {
        events[eventId].phase = Phase.ENDED;
        emit EventEnded(eventId);
    }

    function withdraw(uint256 eventId)
        external
        nonReentrant
        onlyOrganizer(eventId)
        inPhase(eventId, Phase.ENDED)
    {
        Event storage e = events[eventId];
        if (e.withdrawn) revert AlreadyWithdrawn();
        e.withdrawn = true;
        uint256 amount = uint256(e.publicMinted) * e.price;
        emit Withdrawn(eventId, msg.sender, amount);
        tTRY.safeTransfer(msg.sender, amount);
    }

    // ------------------------------------------------------------------ katilimci

    function buy(uint256 eventId) external nonReentrant inPhase(eventId, Phase.SALE) returns (uint256 tokenId) {
        _requireCanHold(eventId, msg.sender);
        if (_soldOut(eventId)) revert SoldOut();
        Event storage e = events[eventId];
        e.publicMinted++;
        tokenId = _issue(eventId, msg.sender, false);
        emit TicketBought(eventId, tokenId, msg.sender, e.price);
        tTRY.safeTransferFrom(msg.sender, address(this), e.price);
    }

    function joinQueue(uint256 eventId) external nonReentrant inPhase(eventId, Phase.SALE) {
        _requireCanHold(eventId, msg.sender);
        if (!_soldOut(eventId)) revert NotSoldOut();

        LinkedList.List storage pool = _pool[eventId];
        uint256 tokenId = pool.head();
        if (tokenId == 0) {
            _queue[eventId].pushBack(uint160(msg.sender));
            emit QueueJoined(eventId, msg.sender);
            tTRY.safeTransferFrom(msg.sender, address(this), events[eventId].price);
        } else {
            pool.remove(tokenId);
            // Saticiya odenen para baskasinin kilitli parasi olmasin diye bedel once alinir.
            tTRY.safeTransferFrom(msg.sender, address(this), events[eventId].price);
            _swap(eventId, tokenId, ownerOf(tokenId), msg.sender);
        }
    }

    /// @notice Her asamada calisir: kapilar acilsa da etkinlik bitse de kilitli para geri alinabilir.
    function leaveQueue(uint256 eventId) external nonReentrant {
        LinkedList.List storage queue = _queue[eventId];
        if (!queue.contains(uint160(msg.sender))) revert NotInQueue();
        queue.remove(uint160(msg.sender));
        emit QueueLeft(eventId, msg.sender);
        tTRY.safeTransfer(msg.sender, events[eventId].price);
    }

    function returnTicket(uint256 tokenId) external nonReentrant {
        Ticket storage t = _ownTicket(tokenId);
        uint256 eventId = t.eventId;
        if (t.used) revert AlreadyUsed();
        if (events[eventId].phase != Phase.SALE) revert WrongPhase();
        if (t.inPool) revert AlreadyInPool();
        if (t.isInvite) revert InviteNotReturnable();

        LinkedList.List storage queue = _queue[eventId];
        uint256 first = queue.head();
        if (first == 0) {
            t.inPool = true;
            _pool[eventId].pushBack(tokenId);
            emit ReturnedToPool(eventId, tokenId, msg.sender);
        } else {
            queue.remove(first);
            _swap(eventId, tokenId, msg.sender, address(uint160(first)));
        }
    }

    function cancelReturn(uint256 tokenId) external {
        Ticket storage t = _ownTicket(tokenId);
        if (!t.inPool) revert NotInPool();
        _leavePool(t, tokenId);
    }

    // ------------------------------------------------------------------ kapi

    function setChallenge(uint256 eventId, uint32 gateId, uint64 slot, bytes32 codeHash)
        external
        inPhase(eventId, Phase.DOORS)
    {
        if (!isGate[eventId][msg.sender]) revert NotGate();
        Challenge storage c = challenges[eventId][gateId][slot];
        if (c.setBlock != 0) revert SlotTaken();
        c.codeHash = codeHash;
        c.setBlock = uint64(block.number);
        emit ChallengeSet(eventId, gateId, slot, codeHash);
    }

    function redeem(uint256 tokenId, uint32 gateId, uint64 slot, bytes8 code) external {
        Ticket storage t = _ownTicket(tokenId);
        uint256 eventId = t.eventId;
        if (events[eventId].phase != Phase.DOORS) revert WrongPhase();
        if (t.used) revert AlreadyUsed();
        Challenge storage c = challenges[eventId][gateId][slot];
        if (c.codeHash != keccak256(abi.encode(eventId, gateId, slot, code))) revert BadCode();
        if (block.number > uint256(c.setBlock) + WINDOW_BLOCKS) revert StaleCode();
        if (t.inPool) _leavePool(t, tokenId); // sahibi vazgecmeden de girebilir
        t.used = true;
        emit TicketRedeemed(eventId, tokenId, msg.sender, gateId, slot);
    }

    // ------------------------------------------------------------------ okuma

    function inQueue(uint256 eventId, address user) external view returns (bool) {
        return _queue[eventId].contains(uint160(user));
    }

    /// @notice Siradakiler, bastan sona. Yalnizca zincir disi okuma icindir.
    function queueOf(uint256 eventId) external view returns (address[] memory users) {
        uint256[] memory ids = _queue[eventId].toArray();
        users = new address[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) users[i] = address(uint160(ids[i]));
    }

    /// @notice Alici bekleyen biletler, bastan sona. Yalnizca zincir disi okuma icindir.
    function poolOf(uint256 eventId) external view returns (uint256[] memory) {
        return _pool[eventId].toArray();
    }

    // ------------------------------------------------------------------ aktarim yasagi

    function approve(address, uint256) public pure override {
        revert TransferDisabled();
    }

    function setApprovalForAll(address, bool) public pure override {
        revert TransferDisabled();
    }

    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        if (_ownerOf(tokenId) != address(0) && !_moving) revert TransferDisabled();
        return super._update(to, tokenId, auth);
    }

    // ------------------------------------------------------------------ dahili

    /// @dev Cagiran, aliciyi siradan veya bileti havuzdan once cikarmis olmalidir.
    function _swap(uint256 eventId, uint256 tokenId, address seller, address buyer) internal {
        uint256 price = events[eventId].price;
        tickets[tokenId].inPool = false;
        ticketOf[eventId][seller] = 0;
        ticketOf[eventId][buyer] = tokenId;
        _moving = true;
        _update(buyer, tokenId, address(0));
        _moving = false;
        emit Swapped(eventId, tokenId, seller, buyer, price);
        tTRY.safeTransfer(seller, price); // alicinin kilitli parasi
    }

    function _issue(uint256 eventId, address to, bool isInvite) internal returns (uint256 tokenId) {
        tokenId = ++tokenCount;
        tickets[tokenId] = Ticket({eventId: eventId, isInvite: isInvite, used: false, inPool: false});
        ticketOf[eventId][to] = tokenId;
        _mint(to, tokenId);
    }

    function _leavePool(Ticket storage t, uint256 tokenId) internal {
        t.inPool = false;
        _pool[t.eventId].remove(tokenId);
        emit ReturnCancelled(t.eventId, tokenId, msg.sender);
    }

    function _ownTicket(uint256 tokenId) internal view returns (Ticket storage) {
        if (_ownerOf(tokenId) != msg.sender) revert NotOwner();
        return tickets[tokenId];
    }

    function _requireCanHold(uint256 eventId, address user) internal view {
        if (!approved[user]) revert NotApproved();
        if (ticketOf[eventId][user] != 0) revert HasTicket();
        if (_queue[eventId].contains(uint160(user))) revert AlreadyInQueue();
    }

    function _soldOut(uint256 eventId) internal view returns (bool) {
        Event storage e = events[eventId];
        return e.publicMinted >= e.capacity - e.organizerQuota;
    }
}
