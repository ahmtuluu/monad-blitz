// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title TestTRY (tTRY) - DEGERSIZ test parasi
/// @notice Gercek urunde odeme TL ile lisansli kurulusta kalir; bu token yalnizca demo icindir.
///         Siradaki kontratina "hazir izinli"dir: kullanicinin ayrica approve islemi gondermesi gerekmez.
contract TestTRY is ERC20, Ownable {
    address public siradaki; // hazir izinli harcayici (bir kez ayarlanir)
    mapping(address => bool) public isMinter; // KayitMasasi

    error SiradakiAlreadySet();
    error NotMinter();

    constructor(address owner_) ERC20("Test TRY", "tTRY") Ownable(owner_) {}

    /// 2 ondalik: 1.500,00 tTRY = 150000
    function decimals() public pure override returns (uint8) {
        return 2;
    }

    function setSiradaki(address s) external onlyOwner {
        if (siradaki != address(0)) revert SiradakiAlreadySet();
        siradaki = s;
    }

    function setMinter(address m, bool allowed) external onlyOwner {
        isMinter[m] = allowed;
    }

    function mint(address to, uint256 amount) external {
        if (!isMinter[msg.sender] && msg.sender != owner()) revert NotMinter();
        _mint(to, amount);
    }

    function allowance(address owner_, address spender) public view override returns (uint256) {
        if (spender != address(0) && spender == siradaki) return type(uint256).max;
        return super.allowance(owner_, spender);
    }

    function _spendAllowance(address owner_, address spender, uint256 value) internal override {
        if (spender != address(0) && spender == siradaki) return;
        super._spendAllowance(owner_, spender, value);
    }
}
