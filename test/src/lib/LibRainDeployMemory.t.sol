// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeployMemory} from "../../../src/lib/LibRainDeployMemory.sol";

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
}
