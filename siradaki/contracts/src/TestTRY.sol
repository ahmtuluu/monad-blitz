// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title tTRY: degersiz test parasi. Gercek TL degildir, gercek urune tasinamaz (v3, Bolum 12).
/// @dev Siradaki kontrati kurulurken olusturur. Basim yetkisi yalnizca ondadir ve degistirilemez.
contract TestTRY is ERC20 {
    address public immutable MINTER;

    error NotMinter();

    constructor() ERC20(unicode"Test TL (değersiz)", "tTRY") {
        MINTER = msg.sender;
    }

    function decimals() public pure override returns (uint8) {
        return 2;
    }

    function mint(address to, uint256 amount) external {
        if (msg.sender != MINTER) revert NotMinter();
        _mint(to, amount);
    }
}
