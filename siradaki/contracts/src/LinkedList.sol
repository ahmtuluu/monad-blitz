// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Cift yonlu bagli liste. Ekleme, bastan alma ve ortadan cikarma dongusuzdur.
/// @dev 0 nobetci dugumdur: next[0] = bas, prev[0] = son. Bu yuzden 0 listeye eklenemez.
///      Ayni ogeyi iki kez eklememek ve listede olmayani cikarmamak cagiranin sorumlulugudur.
library LinkedList {
    struct List {
        mapping(uint256 => uint256) next;
        mapping(uint256 => uint256) prev;
        uint256 size;
    }

    function head(List storage l) internal view returns (uint256) {
        return l.next[0];
    }

    function contains(List storage l, uint256 id) internal view returns (bool) {
        return id != 0 && (l.prev[id] != 0 || l.next[0] == id);
    }

    function pushBack(List storage l, uint256 id) internal {
        uint256 last = l.prev[0];
        l.next[last] = id;
        l.prev[id] = last;
        l.prev[0] = id;
        l.size++;
    }

    function remove(List storage l, uint256 id) internal {
        uint256 p = l.prev[id];
        uint256 n = l.next[id];
        l.next[p] = n;
        l.prev[n] = p;
        delete l.next[id];
        delete l.prev[id];
        l.size--;
    }

    /// @dev Yalnizca zincir disi okuma icin. Durum degistiren fonksiyonlarda kullanmayin.
    function toArray(List storage l) internal view returns (uint256[] memory ids) {
        ids = new uint256[](l.size);
        uint256 id = l.next[0];
        for (uint256 i = 0; i < ids.length; i++) {
            ids[i] = id;
            id = l.next[id];
        }
    }
}
