// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";

contract LibRainDeployDeclarationWordsTest is Test {
    function testEmptyDataHasNoWords() external pure {
        assertEq(LibRainDeployDeclaration.words("").length, 0);
    }

    function testWholeWordsAreReadInOrder(uint256[] memory values) external pure {
        assertEq(LibRainDeployDeclaration.words(abi.encodePacked(values)), values);
    }

    function testPartialTailIsZeroPaddedOnTheRight(bytes memory data) external pure {
        vm.assume(data.length % 32 != 0);
        uint256[] memory values = LibRainDeployDeclaration.words(data);
        assertEq(values.length, data.length / 32 + 1);
        for (uint256 i = 0; i < values.length; i++) {
            for (uint256 b = 0; b < 32; b++) {
                uint256 at = i * 32 + b;
                uint8 expected = at < data.length ? uint8(data[at]) : 0;
                assertEq(uint8(values[i] >> (8 * (31 - b))), expected);
            }
        }
    }

    function testPartialTailIgnoresBytesPastTheEnd() external pure {
        bytes memory data = abi.encodePacked(bytes32(type(uint256).max));
        assembly ("memory-safe") {
            mstore(data, 1)
        }
        uint256[] memory values = LibRainDeployDeclaration.words(data);
        assertEq(values.length, 1);
        assertEq(values[0], uint256(0xff) << 248);
    }

    function testConcatValuesIsAThenB(uint256[] memory a, uint256[] memory b) external pure {
        uint256[] memory values = LibRainDeployDeclaration.concatValues(a, b);
        assertEq(values.length, a.length + b.length);
        for (uint256 i = 0; i < a.length; i++) {
            assertEq(values[i], a[i]);
        }
        for (uint256 i = 0; i < b.length; i++) {
            assertEq(values[a.length + i], b[i]);
        }
    }
}
