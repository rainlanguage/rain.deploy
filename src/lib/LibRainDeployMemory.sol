// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// @title LibRainDeployMemory
/// @notice Reclaims the memory a loop iteration allocated. Memory is never freed within a call and expanding it costs
/// quadratically, so a check looping over hundreds of suites or records otherwise pays for every earlier iteration's
/// garbage.
library LibRainDeployMemory {
    /// @return The free memory pointer.
    function freeMemoryPointer() internal pure returns (uint256) {
        uint256 pointer;
        assembly ("memory-safe") {
            pointer := mload(0x40)
        }
        return pointer;
    }

    /// Frees everything allocated since `freeMemoryPointer` returned `pointer`. The caller MUST NOT read anything
    /// allocated since, nor have stored a reference to it in anything allocated before.
    /// @param pointer A free memory pointer `freeMemoryPointer` returned earlier in this call.
    function reclaim(uint256 pointer) internal pure {
        assembly ("memory-safe") {
            mstore(0x40, pointer)
        }
    }
}
