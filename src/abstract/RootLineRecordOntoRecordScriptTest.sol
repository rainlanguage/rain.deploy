// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {RootLineRecordScriptTest} from "./RootLineRecordScriptTest.sol";

/// @title RootLineRecordOntoRecordScriptTest
/// @notice A record script whose `onto` is a record, not genesis, so a line
/// before its `onto` exists and its pre-flight refuses it.
abstract contract RootLineRecordOntoRecordScriptTest is RootLineRecordScriptTest {
    function beforeOntoPreflightRefusal(bytes32 lineHead) internal view virtual returns (bytes memory) {
        return unexpectedLineRefusal(lineHead);
    }

    function testPreflightRefusesTheLineBeforeItsOnto() external {
        assertTrue(vm.revertToState(sBeforeOnto), "snapshot before the onto");
        bytes32 lineHead = head();
        assertTrue(lineHead != declaredOnto(), "line before the onto");
        vm.expectRevert(beforeOntoPreflightRefusal(lineHead));
        sScript.callPreflight();
    }
}
