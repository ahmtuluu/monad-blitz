// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

/// @title YankiTicket - karaborsaya gecit vermeyen, kapida sesle dogrulanan, kisiye bagli bilet
/// @notice Para ve kisisel veri zincir disinda. Kurallar, sahiplik, kota ve kapi kaniti zincirde.
///         Tasarim: YANKI_BILET_TEKNIK_v2.md (Bolum 7). Dokumandan sapmalar dosya sonundaki notta.
contract YankiTicket is ERC721, AccessControl, EIP712 {
    // ------------------------------------------------------------------ roller ve sabitler
    bytes32 public constant ORGANIZER_ROLE = keccak256("ORGANIZER_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    uint64 public constant RESERVATION_TTL = 15 minutes;
    uint64 public constant WINDOW_BLOCKS = 10; // ~4 sn @ 400 ms
    uint8 public constant MAX_HELD_PER_PERSON = 2;
    uint8 public constant MAX_SKIPS = 10;

    bytes32 public constant LIST_TYPEHASH = keccak256("ListForReturn(uint256 tokenId,uint256 nonce,uint256 deadline)");

    // ------------------------------------------------------------------ veri
    struct Event {
        address organizer;
        uint32 capacity;
        uint32 organizerQuota; // SONRADAN DEGISMEZ
        uint32 publicMinted;
        uint32 inviteMinted;
        uint64 priceKurus;
        uint8 perBuyerLimit;
        uint64 doorsOpen;
        uint64 endTime;
        bool exists;
    }

    struct Ticket {
        uint256 eventId;
        bytes32 holderId; // bileti KULLANACAK kisi (tuzlu kullanici ID hash'i)
        bool isInvite;
        bool used;
        bool listed;
        address reservedFor;
        uint64 reservedUntil;
    }

    struct Challenge {
        bytes32 codeHash; // keccak256(abi.encodePacked(eventId, gateId, slot, code))
        uint64 setBlock;
    }

    uint256 public eventCount;
    uint256 public tokenCount;

    mapping(uint256 => Event) public events;
    mapping(uint256 => Ticket) public tickets;
    mapping(uint256 => mapping(bytes32 => uint8)) public purchasedBy;
    mapping(uint256 => mapping(bytes32 => uint8)) public heldBy;

    /// eventId => kapi adresi => gateId (0 = yetkisiz). gateId'yi organizator atar, cakisma olmaz.
    mapping(uint256 => mapping(address => uint16)) public gateIdOf;
    mapping(uint256 => mapping(uint16 => address)) public gateAddressOf;
    mapping(uint256 => mapping(uint16 => mapping(uint64 => Challenge))) public challenges;

    mapping(uint256 => address[]) internal waitlist;
    mapping(uint256 => uint256) public waitHead;
    mapping(uint256 => mapping(address => bool)) public inWaitlist;

    /// Havuza birakilmis ama henuz kimseye ayrilmamis biletler (FIFO).
    mapping(uint256 => uint256[]) internal pool;
    mapping(uint256 => uint256) public poolHead;

    mapping(address => bytes32) public holderIdOf;
    mapping(address => uint256) public sigNonces;

    bool private _internalTransfer;

    // ------------------------------------------------------------------ olaylar
    event EventCreated(uint256 indexed eventId, address indexed organizer, uint32 capacity, uint32 organizerQuota, uint64 priceKurus);
    event GateSet(uint256 indexed eventId, address indexed gate, uint16 gateId, bool allowed);
    event TicketMinted(uint256 indexed eventId, uint256 indexed tokenId, address indexed to, bool isInvite);
    event ReturnedToPool(uint256 indexed eventId, uint256 indexed tokenId, address indexed seller);
    event WaitlistJoined(uint256 indexed eventId, address indexed user, uint256 position);
    event Reserved(uint256 indexed eventId, uint256 indexed tokenId, address indexed user, uint64 until);
    event ReservationExpired(uint256 indexed eventId, uint256 indexed tokenId, address indexed user);
    event Resold(uint256 indexed eventId, uint256 indexed tokenId, address from, address to);
    event Unlisted(uint256 indexed eventId, uint256 indexed tokenId);
    event ChallengeSet(uint256 indexed eventId, uint16 indexed gateId, uint64 indexed slot, uint64 setBlock);
    event TicketRedeemed(uint256 indexed eventId, uint256 indexed tokenId, uint16 gateId, uint64 slot);
    event GateRejected(uint256 indexed eventId, uint256 indexed tokenId, uint16 gateId);

    // ------------------------------------------------------------------ hatalar
    error TransferDisabled();
    error NotOwner();
    error BadSignature();
    error Expired();
    error CapacityFull();
    error QuotaFull();
    error BuyerLimit();
    error HolderLimit();
    error HolderMismatch();
    error AlreadyUsed();
    error NotUsed();
    error AlreadyListed();
    error NotListed();
    error NotReserved();
    error ReservationActive();
    error BadCode();
    error StaleCode();
    error NoChallenge();
    error ChallengeExists();
    error NotGate();
    error GateIdTaken();
    error NotOrganizer();
    error OutsideDoorWindow();
    error SalesClosed();
    error DoorsNotOpen();
    error AlreadyInWaitlist();
    error UnknownEvent();
    error BadParams();

    constructor(address admin, address minter) ERC721("Yanki Bilet", "YANKI") EIP712("YankiTicket", "1") {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, minter);
    }

    // ================================================================== organizator

    function createEvent(
        uint32 capacity,
        uint32 organizerQuota,
        uint64 priceKurus,
        uint8 perBuyerLimit,
        uint64 doorsOpen,
        uint64 endTime
    ) external onlyRole(ORGANIZER_ROLE) returns (uint256 eventId) {
        if (capacity == 0 || organizerQuota > capacity || perBuyerLimit == 0) revert BadParams();
        if (doorsOpen <= block.timestamp || endTime <= doorsOpen) revert BadParams();
        eventId = ++eventCount;
        events[eventId] = Event({
            organizer: msg.sender,
            capacity: capacity,
            organizerQuota: organizerQuota,
            publicMinted: 0,
            inviteMinted: 0,
            priceKurus: priceKurus,
            perBuyerLimit: perBuyerLimit,
            doorsOpen: doorsOpen,
            endTime: endTime,
            exists: true
        });
        emit EventCreated(eventId, msg.sender, capacity, organizerQuota, priceKurus);
    }

    /// @param gateId 1..65535, ses paketinde tasinir. Ayni etkinlikte iki cihaz ayni ID'yi alamaz.
    function setGate(uint256 eventId, address gate, uint16 gateId, bool allowed) external {
        Event storage e = _event(eventId);
        if (msg.sender != e.organizer) revert NotOrganizer();
        if (allowed) {
            if (gateId == 0) revert BadParams();
            address current = gateAddressOf[eventId][gateId];
            if (current != address(0) && current != gate) revert GateIdTaken();
            uint16 old = gateIdOf[eventId][gate];
            if (old != 0 && old != gateId) delete gateAddressOf[eventId][old];
            gateIdOf[eventId][gate] = gateId;
            gateAddressOf[eventId][gateId] = gate;
        } else {
            gateId = gateIdOf[eventId][gate];
            if (gateId != 0) delete gateAddressOf[eventId][gateId];
            delete gateIdOf[eventId][gate];
        }
        emit GateSet(eventId, gate, gateId, allowed);
    }

    // ================================================================== basim (backend)

    function mint(uint256 eventId, address to, bytes32 holderId, bytes32 purchaserId)
        external
        onlyRole(MINTER_ROLE)
        returns (uint256 tokenId)
    {
        Event storage e = _salesOpen(eventId);
        if (e.publicMinted >= e.capacity - e.organizerQuota) revert CapacityFull();
        if (purchasedBy[eventId][purchaserId] >= e.perBuyerLimit) revert BuyerLimit();
        e.publicMinted++;
        purchasedBy[eventId][purchaserId]++;
        tokenId = _mintTicket(eventId, to, holderId, false);
    }

    function mintInvite(uint256 eventId, address to, bytes32 holderId)
        external
        onlyRole(MINTER_ROLE)
        returns (uint256 tokenId)
    {
        Event storage e = _salesOpen(eventId);
        if (e.inviteMinted >= e.organizerQuota) revert QuotaFull();
        e.inviteMinted++;
        tokenId = _mintTicket(eventId, to, holderId, true);
    }

    // ================================================================== iade havuzu ve bekleme listesi

    /// @notice Bilet sahibinin EIP-712 imzasiyla bileti havuza birakir (relayer gonderir, sahibin gas'i gerekmez).
    function listForReturn(uint256 tokenId, uint256 deadline, bytes calldata sig) external {
        if (block.timestamp > deadline) revert Expired();
        address owner = _requireOwned(tokenId);
        bytes32 digest = _hashTypedDataV4(keccak256(abi.encode(LIST_TYPEHASH, tokenId, sigNonces[owner], deadline)));
        if (ECDSA.recover(digest, sig) != owner) revert BadSignature();
        sigNonces[owner]++;

        Ticket storage t = tickets[tokenId];
        if (t.used) revert AlreadyUsed();
        if (t.listed) revert AlreadyListed();
        _salesOpen(t.eventId);
        t.listed = true;
        emit ReturnedToPool(t.eventId, tokenId, owner);
        _reserveNext(t.eventId, tokenId);
    }

    function joinWaitlist(uint256 eventId, address user, bytes32 holderId) external onlyRole(MINTER_ROLE) {
        _salesOpen(eventId);
        if (inWaitlist[eventId][user]) revert AlreadyInWaitlist();
        _bindHolder(user, holderId);
        if (heldBy[eventId][holderId] >= MAX_HELD_PER_PERSON) revert HolderLimit();
        inWaitlist[eventId][user] = true;
        waitlist[eventId].push(user);
        emit WaitlistJoined(eventId, user, waitlist[eventId].length - waitHead[eventId]);
        matchPool(eventId);
    }

    /// @notice Havuzda bekleyen biletleri sirayla bekleme listesine eslestirir. Herkes cagirabilir.
    function matchPool(uint256 eventId) public {
        if (block.timestamp >= _event(eventId).doorsOpen) return; // kapilar acildiysa yeni rezervasyon yok
        uint256[] storage p = pool[eventId];
        while (poolHead[eventId] < p.length && waitHead[eventId] < waitlist[eventId].length) {
            uint256 tokenId = p[poolHead[eventId]];
            poolHead[eventId]++;
            Ticket storage t = tickets[tokenId];
            if (!t.listed || t.reservedFor != address(0)) continue; // bayat kayit
            if (!_reserveNext(eventId, tokenId)) return; // atlama siniri doldu ya da kimse uygun degil
        }
    }

    /// @notice TL odemesi alininca backend cagirir: bilet rezerve edilen kisiye gecer.
    function completeResale(uint256 tokenId) external onlyRole(MINTER_ROLE) {
        Ticket storage t = tickets[tokenId];
        if (!t.listed) revert NotListed();
        address buyer = t.reservedFor;
        if (buyer == address(0)) revert NotReserved();
        if (block.timestamp > t.reservedUntil) revert Expired();
        bytes32 buyerHolder = holderIdOf[buyer];
        if (heldBy[t.eventId][buyerHolder] >= MAX_HELD_PER_PERSON) revert HolderLimit();

        address seller = _requireOwned(tokenId);
        heldBy[t.eventId][t.holderId]--; // satici sayaci ANCAK satis tamamlaninca azalir (#C8)
        heldBy[t.eventId][buyerHolder]++;
        t.holderId = buyerHolder; // kapida artik ALICININ fotografi cikar
        t.listed = false;
        t.reservedFor = address(0);
        t.reservedUntil = 0;

        _internalTransfer = true;
        _transfer(seller, buyer, tokenId);
        _internalTransfer = false;
        emit Resold(t.eventId, tokenId, seller, buyer);
    }

    function expireReservation(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        if (t.reservedFor == address(0)) revert NotReserved();
        if (block.timestamp <= t.reservedUntil) revert ReservationActive();
        address user = t.reservedFor;
        t.reservedFor = address(0);
        t.reservedUntil = 0;
        emit ReservationExpired(t.eventId, tokenId, user);
        if (block.timestamp < events[t.eventId].doorsOpen) _reserveNext(t.eventId, tokenId);
    }

    /// @notice (#C7) Kapilar acildiktan sonra havuzda kalan bilet saticiya geri doner ve kullanilabilir.
    function unlistAfterDoorsOpen(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        if (!t.listed) revert NotListed();
        if (block.timestamp < events[t.eventId].doorsOpen) revert SalesClosed();
        t.listed = false;
        t.reservedFor = address(0);
        t.reservedUntil = 0;
        emit Unlisted(t.eventId, tokenId);
    }

    // ================================================================== kapi

    function setChallenge(uint256 eventId, uint64 slot, bytes32 codeHash) external {
        Event storage e = _event(eventId);
        uint16 gateId = gateIdOf[eventId][msg.sender];
        if (gateId == 0) revert NotGate();
        if (block.timestamp < e.doorsOpen || block.timestamp > e.endTime) revert OutsideDoorWindow();
        Challenge storage c = challenges[eventId][gateId][slot];
        if (c.setBlock != 0) revert ChallengeExists();
        if (codeHash == bytes32(0)) revert BadParams();
        c.codeHash = codeHash;
        c.setBlock = uint64(block.number);
        emit ChallengeSet(eventId, gateId, slot, uint64(block.number));
    }

    function redeem(uint256 tokenId, uint16 gateId, uint64 slot, bytes calldata code) external {
        if (_requireOwned(tokenId) != msg.sender) revert NotOwner();
        Ticket storage t = tickets[tokenId];
        if (t.used) revert AlreadyUsed();
        if (t.listed) revert AlreadyListed();
        Event storage e = events[t.eventId];
        if (block.timestamp < e.doorsOpen || block.timestamp > e.endTime) revert OutsideDoorWindow();
        Challenge storage c = challenges[t.eventId][gateId][slot];
        if (c.setBlock == 0) revert NoChallenge();
        if (block.number > c.setBlock + WINDOW_BLOCKS) revert StaleCode();
        if (codeHashOf(t.eventId, gateId, slot, code) != c.codeHash) revert BadCode();
        t.used = true;
        emit TicketRedeemed(t.eventId, tokenId, gateId, slot);
    }

    /// @notice (#K7) Gorevli fotograf uyusmazliginda reddeder. Bilet yanmis kalir, itiraz zincir disinda.
    function rejectAtGate(uint256 tokenId) external {
        Ticket storage t = tickets[tokenId];
        uint16 gateId = gateIdOf[t.eventId][msg.sender];
        if (gateId == 0) revert NotGate();
        if (!t.used) revert NotUsed();
        emit GateRejected(t.eventId, tokenId, gateId);
    }

    // ================================================================== okuma

    function codeHashOf(uint256 eventId, uint16 gateId, uint64 slot, bytes memory code) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(eventId, gateId, slot, code));
    }

    function waitlistLength(uint256 eventId) external view returns (uint256) {
        return waitlist[eventId].length - waitHead[eventId];
    }

    function waitlistAt(uint256 eventId, uint256 index) external view returns (address) {
        return waitlist[eventId][index];
    }

    function poolLength(uint256 eventId) external view returns (uint256) {
        return pool[eventId].length - poolHead[eventId];
    }

    function domainSeparator() external view returns (bytes32) {
        return _domainSeparatorV4();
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

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }

    // ================================================================== dahili

    function _event(uint256 eventId) internal view returns (Event storage e) {
        e = events[eventId];
        if (!e.exists) revert UnknownEvent();
    }

    function _salesOpen(uint256 eventId) internal view returns (Event storage e) {
        e = _event(eventId);
        if (block.timestamp >= e.doorsOpen) revert SalesClosed();
    }

    function _bindHolder(address user, bytes32 holderId) internal {
        if (holderId == bytes32(0)) revert BadParams();
        bytes32 current = holderIdOf[user];
        if (current == bytes32(0)) holderIdOf[user] = holderId;
        else if (current != holderId) revert HolderMismatch();
    }

    function _mintTicket(uint256 eventId, address to, bytes32 holderId, bool isInvite) internal returns (uint256 tokenId) {
        _bindHolder(to, holderId);
        if (heldBy[eventId][holderId] >= MAX_HELD_PER_PERSON) revert HolderLimit();
        heldBy[eventId][holderId]++;
        tokenId = ++tokenCount;
        tickets[tokenId] = Ticket({
            eventId: eventId,
            holderId: holderId,
            isInvite: isInvite,
            used: false,
            listed: false,
            reservedFor: address(0),
            reservedUntil: 0
        });
        _mint(to, tokenId);
        emit TicketMinted(eventId, tokenId, to, isInvite);
    }

    /// @return reserved bilet birine ayrildiysa true. Ayrilmadiysa bilet havuz kuyruguna eklenir.
    function _reserveNext(uint256 eventId, uint256 tokenId) internal returns (bool reserved) {
        address seller = _ownerOf(tokenId);
        address[] storage w = waitlist[eventId];
        uint256 head = waitHead[eventId];
        for (uint256 skips = 0; head < w.length && skips <= MAX_SKIPS; skips++) {
            address user = w[head];
            head++;
            inWaitlist[eventId][user] = false;
            if (user == seller) continue; // satici kendi biletini alamaz
            if (heldBy[eventId][holderIdOf[user]] >= MAX_HELD_PER_PERSON) continue;
            waitHead[eventId] = head;
            Ticket storage t = tickets[tokenId];
            t.reservedFor = user;
            t.reservedUntil = uint64(block.timestamp) + RESERVATION_TTL;
            emit Reserved(eventId, tokenId, user, t.reservedUntil);
            return true;
        }
        waitHead[eventId] = head;
        pool[eventId].push(tokenId);
        return false;
    }
}

/*
Dokumandan (v2) bilincli sapmalar:
1. gateId'yi kapi cihazi degil organizator atar: setGate(eventId, gate, gateId, allowed).
   Iki cihaz ayni gateId'yi kullanip birbirinin challenge'ini engelleyemez. setChallenge gateId'yi
   cagiranin adresinden bulur (parametre degil).
2. #C7 karari: kapilar acilinca satilamamis havuz bileti unlistAfterDoorsOpen ile saticiya doner.
3. #K7 karari: rejectAtGate yalnizca GateRejected olayi yazar; bilet "used" kalir.
4. Havuz kuyrugu (pool) eklendi: bekleme listesi bosken birakilan bilet, sonra gelen kisiye
   joinWaitlist/matchPool ile ayrilir. Dokumanda bu durum tanimsizdi.
5. _bindHolder: bir adres tek bir holderId'ye baglanir (HolderMismatch). Ayni cuzdanin farkli
   kisiler adina bilet tutmasini engeller.
*/
