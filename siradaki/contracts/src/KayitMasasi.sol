// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {TestTRY} from "./TestTRY.sol";

/// @title KayitMasasi - toplu kayit ve MON havuzu
/// @notice Monad "Reserve Balance": 10 MON altindaki bir CUZDAN birkac blokta bir MON gonderebilir.
///         Bu yuzden sunucu her kayitta MON gondermez; MON'u bu kontrat dagitir, 20 kisi tek islemde.
contract KayitMasasi is Ownable {
    TestTRY public immutable money;

    mapping(address => bool) public isOperator; // sunucu
    mapping(address => bool) public registered;
    uint256 public registeredCount;
    uint256 public gasDrop; // kisi basi MON (wei)
    uint256 public moneyDrop; // kisi basi tTRY

    event Registered(address indexed user, bool gasSent);
    event DropsSet(uint256 gasDrop, uint256 moneyDrop);

    error NotOperator();
    error SendFailed();

    constructor(address owner_, TestTRY money_, uint256 gasDrop_, uint256 moneyDrop_) Ownable(owner_) {
        money = money_;
        gasDrop = gasDrop_;
        moneyDrop = moneyDrop_;
    }

    receive() external payable {}

    function setOperator(address op, bool allowed) external onlyOwner {
        isOperator[op] = allowed;
    }

    function setDrops(uint256 gasDrop_, uint256 moneyDrop_) external onlyOwner {
        gasDrop = gasDrop_;
        moneyDrop = moneyDrop_;
        emit DropsSet(gasDrop_, moneyDrop_);
    }

    /// @notice Onayli kisileri kaydeder, her birine tTRY basar ve (havuz yetiyorsa) MON gonderir.
    ///         Zaten kayitli adresler atlanir; tek bir alicinin hatasi butun grubu durdurmaz.
    function registerBatch(address[] calldata users) external {
        if (!isOperator[msg.sender] && msg.sender != owner()) revert NotOperator();
        uint256 drop = gasDrop;
        for (uint256 i = 0; i < users.length; i++) {
            address u = users[i];
            if (u == address(0) || registered[u]) continue;
            registered[u] = true;
            registeredCount++;
            if (moneyDrop > 0) money.mint(u, moneyDrop);
            bool sent;
            if (drop > 0 && address(this).balance >= drop) {
                (sent,) = payable(u).call{value: drop}("");
            }
            emit Registered(u, sent);
        }
    }

    function sweep(address payable to) external onlyOwner {
        (bool ok,) = to.call{value: address(this).balance}("");
        if (!ok) revert SendFailed();
    }
}
