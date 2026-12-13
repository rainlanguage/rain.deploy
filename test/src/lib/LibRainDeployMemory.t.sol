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
}
