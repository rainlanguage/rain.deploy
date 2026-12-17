// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {FREED_MEMORY, LibRainDeployMemory} from "../../../src/lib/LibRainDeployMemory.sol";

contract LibRainDeployMemoryTest is Test {
    /// `reclaim` hands the next allocation the memory freed since `freeMemoryPointer`.
    function testReclaimReusesTheFreedMemory(uint8 length) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes memory first = new bytes(uint256(length) + 1);
        assertGt(LibRainDeployMemory.freeMemoryPointer(), pointer);
        LibRainDeployMemory.reclaim(pointer);
        assertEq(LibRainDeployMemory.freeMemoryPointer(), pointer);
        bytes memory second = new bytes(1);
        uint256 firstAt;
        uint256 secondAt;
        assembly ("memory-safe") {
            firstAt := first
            secondAt := second
        }
        assertEq(secondAt, firstAt);
    }

    /// `reclaimKeeping` moves the kept bytes, unchanged, to the reclaimed pointer, and frees everything after them.
    function testReclaimKeepingMovesTheKeptBytesDown(bytes memory content, uint8 garbage) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        new bytes(garbage);
        bytes memory kept = bytes.concat(content);
        bytes memory moved = LibRainDeployMemory.reclaimKeeping(pointer, kept);
        uint256 movedAt;
        assembly ("memory-safe") {
            movedAt := moved
        }
        assertEq(movedAt, pointer);
        assertEq(moved, content);
        assertEq(LibRainDeployMemory.freeMemoryPointer(), pointer + 0x20 + (content.length + 0x1f) / 0x20 * 0x20);
    }

    /// Nothing allocated before the kept bytes is needed for them to survive the move.
    function testReclaimKeepingWithNothingBeforeTheKeptBytes(bytes memory content) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes memory moved = LibRainDeployMemory.reclaimKeeping(pointer, bytes.concat(content));
        assertEq(moved, content);
    }

    /// Reads the range without allocating or calling out, either of which would write over it.
    function isFreed(uint256 from, uint256 to) internal pure returns (bool) {
        bool freed = true;
        uint256 value = FREED_MEMORY;
        assembly ("memory-safe") {
            for {} lt(from, to) { from := add(from, 0x20) } { freed := and(freed, eq(mload(from), value)) }
        }
        return freed;
    }

    /// A pointer into memory `reclaim` freed reads `FREED_MEMORY`, not what was written there.
    function testReclaimOverwritesTheFreedMemory(uint8 length) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes memory dangling = new bytes(uint256(length) + 1);
        dangling[0] = 0x01;
        uint256 end = LibRainDeployMemory.freeMemoryPointer();
        LibRainDeployMemory.reclaim(pointer);
        bool freed = isFreed(pointer, end);
        assertTrue(freed);
        assertEq(dangling.length, type(uint256).max);
    }

    /// `reclaimKeeping` overwrites everything it frees after the moved bytes, and nothing of them.
    function testReclaimKeepingOverwritesOnlyWhatItFrees(bytes memory content, uint8 garbage) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        new bytes(garbage);
        bytes memory kept = bytes.concat(content);
        uint256 end = LibRainDeployMemory.freeMemoryPointer();
        bytes memory moved = LibRainDeployMemory.reclaimKeeping(pointer, kept);
        bool freed = isFreed(LibRainDeployMemory.freeMemoryPointer(), end);
        assertTrue(freed);
        assertEq(moved, content);
    }
}
