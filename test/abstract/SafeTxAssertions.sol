// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {SafeTx} from "../../src/lib/LibSafeTx.sol";

abstract contract SafeTxAssertions is Test {
    function assertTxs(SafeTx[] memory actual, SafeTx[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(actual[i].to, expected[i].to);
            assertEq(actual[i].value, expected[i].value);
            assertEq(actual[i].data, expected[i].data);
            assertEq(uint256(actual[i].operation), uint256(expected[i].operation));
        }
    }
}
