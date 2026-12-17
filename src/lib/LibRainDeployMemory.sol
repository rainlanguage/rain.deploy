// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// @dev Every freed word is overwritten with this, so a dangling pointer reads garbage at once rather than whatever a
/// later allocation puts there.
uint256 constant FREED_MEMORY = type(uint256).max;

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

    /// Frees everything allocated since `freeMemoryPointer` returned `pointer`, overwriting it with `FREED_MEMORY`.
    /// The caller MUST NOT read anything allocated since, nor have stored a reference to it in anything allocated
    /// before.
    /// @param pointer A free memory pointer `freeMemoryPointer` returned earlier in this call.
    function reclaim(uint256 pointer) internal pure {
        uint256 freed = pointer;
        uint256 end = freeMemoryPointer();
        uint256 value = FREED_MEMORY;
        assembly ("memory-safe") {
            for {} lt(freed, end) { freed := add(freed, 0x20) } { mstore(freed, value) }
            mstore(0x40, pointer)
        }
    }

    /// `reclaim`, keeping `kept`: moves it down to `pointer` and frees everything else allocated since, overwriting
    /// it with `FREED_MEMORY`. The caller MUST NOT read anything else allocated since, nor `kept` other than through
    /// the returned copy.
    /// @param pointer A free memory pointer `freeMemoryPointer` returned earlier in this call.
    /// @param kept Bytes allocated since `pointer` was taken.
    /// @return `kept`, at `pointer`.
    function reclaimKeeping(uint256 pointer, bytes memory kept) internal pure returns (bytes memory) {
        bytes memory moved;
        uint256 freed;
        assembly ("memory-safe") {
            let size := add(0x20, mload(kept))
            mcopy(pointer, kept, size)
            moved := pointer
            freed := add(pointer, and(add(size, 0x1f), not(0x1f)))
        }
        reclaim(freed);
        return moved;
    }
}
