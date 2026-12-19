// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Yanki - sesle "oradaydim" kaniti
/// @notice Akis (her periyotta):
///   1. Verici yeni bir kod uretir, hash'ini setCode ile zincire yazar, kodu sesle yayinlar.
///   2. Katilimci kodu duyar ve checkIn ile SADECE kendi adresine bagli bir taahhut (commitment) gonderir.
///      Kodun kendisi zincire yazilmaz, bu yuzden zinciri ya da mempool'u izleyen biri kodu kopyalayamaz.
///   3. Pencere kapaninca verici revealCode ile kodu aciklar.
///   4. Katilimci (ya da herhangi biri) confirm ile katilimi kesinlestirir.
contract Yanki {
    struct Room {
        address beacon;
        uint64 lastSlot;
        uint32 attendeeCount;
        string name;
    }

    struct Slot {
        bytes32 codeHash; // keccak256(abi.encodePacked(roomId, slot, code))
        uint64 setBlock; // setCode'un islendigi blok
        bool revealed;
        bytes code; // revealCode sonrasi dolar
    }

    struct Commit {
        uint64 slot;
        uint64 blockNumber;
        bytes32 commitment; // keccak256(abi.encodePacked(roomId, slot, code, attendee))
    }

    /// @notice checkIn icin kodun gecerli oldugu blok sayisi (~400ms/blok).
    uint64 public immutable window;

    uint256 public roomCount;
    mapping(uint256 => Room) public rooms;
    mapping(uint256 => mapping(uint64 => Slot)) internal slots;
    mapping(uint256 => mapping(address => Commit)) public commits;
    mapping(uint256 => mapping(address => bool)) public attended;

    event RoomCreated(uint256 indexed roomId, address indexed beacon, string name);
    event CodeSet(uint256 indexed roomId, uint64 indexed slot, bytes32 codeHash);
    event CheckedIn(uint256 indexed roomId, address indexed attendee, uint64 indexed slot);
    event CodeRevealed(uint256 indexed roomId, uint64 indexed slot);
    event Attended(uint256 indexed roomId, address indexed attendee, uint64 slot);

    error NotBeacon();
    error UnknownRoom();
    error SlotNotIncreasing();
    error EmptyHash();
    error UnknownSlot();
    error WindowClosed();
    error WindowStillOpen();
    error WrongCode();
    error AlreadyRevealed();
    error AlreadyAttended();
    error NotPresent();

    constructor(uint64 window_) {
        window = window_;
    }

    // ------------------------------------------------------------------ verici

    function createRoom(string calldata name) external returns (uint256 roomId) {
        roomId = ++roomCount;
        rooms[roomId].beacon = msg.sender;
        rooms[roomId].name = name;
        emit RoomCreated(roomId, msg.sender, name);
    }

    function setCode(uint256 roomId, uint64 slot, bytes32 codeHash) external {
        Room storage r = _beaconRoom(roomId);
        if (slot <= r.lastSlot) revert SlotNotIncreasing();
        if (codeHash == bytes32(0)) revert EmptyHash();
        r.lastSlot = slot;
        Slot storage s = slots[roomId][slot];
        s.codeHash = codeHash;
        s.setBlock = uint64(block.number);
        emit CodeSet(roomId, slot, codeHash);
    }

    function revealCode(uint256 roomId, uint64 slot, bytes calldata code) external {
        _beaconRoom(roomId);
        Slot storage s = slots[roomId][slot];
        if (s.setBlock == 0) revert UnknownSlot();
        if (s.revealed) revert AlreadyRevealed();
        if (block.number <= s.setBlock + window) revert WindowStillOpen();
        if (codeHashOf(roomId, slot, code) != s.codeHash) revert WrongCode();
        s.revealed = true;
        s.code = code;
        emit CodeRevealed(roomId, slot);
    }

    // ------------------------------------------------------------------ katilimci

    /// @param commitment commitmentOf(roomId, slot, duyulanKod, msg.sender)
    function checkIn(uint256 roomId, uint64 slot, bytes32 commitment) external {
        if (rooms[roomId].beacon == address(0)) revert UnknownRoom();
        Slot storage s = slots[roomId][slot];
        if (s.setBlock == 0) revert UnknownSlot();
        if (block.number > s.setBlock + window) revert WindowClosed();
        // Ayni oda icin son gonderilen taahhut gecerlidir (yanlis cozulen kod duzeltilebilir).
        commits[roomId][msg.sender] = Commit(slot, uint64(block.number), commitment);
        emit CheckedIn(roomId, msg.sender, slot);
    }

    /// @notice Kod aciklandiktan sonra katilimi kesinlestirir. Herkes cagirabilir (ornegin panel ya da katilimci).
    function confirm(uint256 roomId, address attendee) external {
        if (attended[roomId][attendee]) revert AlreadyAttended();
        if (!isPresent(roomId, attendee)) revert NotPresent();
        attended[roomId][attendee] = true;
        rooms[roomId].attendeeCount += 1;
        emit Attended(roomId, attendee, commits[roomId][attendee].slot);
    }

    // ------------------------------------------------------------------ okuma

    function isPresent(uint256 roomId, address attendee) public view returns (bool) {
        Commit memory c = commits[roomId][attendee];
        if (c.blockNumber == 0) return false;
        Slot storage s = slots[roomId][c.slot];
        if (!s.revealed) return false;
        return commitmentOf(roomId, c.slot, s.code, attendee) == c.commitment;
    }

    function getSlot(uint256 roomId, uint64 slot)
        external
        view
        returns (bytes32 codeHash, uint64 setBlock, bool revealed, bytes memory code)
    {
        Slot storage s = slots[roomId][slot];
        return (s.codeHash, s.setBlock, s.revealed, s.code);
    }

    function codeHashOf(uint256 roomId, uint64 slot, bytes memory code) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(roomId, slot, code));
    }

    function commitmentOf(uint256 roomId, uint64 slot, bytes memory code, address attendee)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encodePacked(roomId, slot, code, attendee));
    }

    // ------------------------------------------------------------------ dahili

    function _beaconRoom(uint256 roomId) internal view returns (Room storage r) {
        r = rooms[roomId];
        if (r.beacon == address(0)) revert UnknownRoom();
        if (r.beacon != msg.sender) revert NotBeacon();
    }
}
