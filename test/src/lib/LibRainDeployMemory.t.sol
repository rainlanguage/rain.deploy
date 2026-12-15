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

    function assertFreed(uint256 from, uint256 to) internal pure {
        for (uint256 at = from; at < to; at += 0x20) {
            uint256 word;
            assembly ("memory-safe") {
                word := mload(at)
            }
            assertEq(word, FREED_MEMORY);
        }
    }

    /// A pointer into memory `reclaim` freed reads `FREED_MEMORY`, not what was written there.
    function testReclaimOverwritesTheFreedMemory(uint8 length) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes memory dangling = new bytes(uint256(length) + 1);
        dangling[0] = 0x01;
        uint256 end = LibRainDeployMemory.freeMemoryPointer();
        LibRainDeployMemory.reclaim(pointer);
        assertFreed(pointer, end);
        assertEq(dangling.length, type(uint256).max);
    }

    /// `reclaimKeeping` overwrites everything it frees after the moved bytes, and nothing of them.
    function testReclaimKeepingOverwritesOnlyWhatItFrees(bytes memory content, uint8 garbage) external pure {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        new bytes(garbage);
        bytes memory kept = bytes.concat(content);
        uint256 end = LibRainDeployMemory.freeMemoryPointer();
        bytes memory moved = LibRainDeployMemory.reclaimKeeping(pointer, kept);
        assertEq(moved, content);
        assertFreed(LibRainDeployMemory.freeMemoryPointer(), end);
    }
}
