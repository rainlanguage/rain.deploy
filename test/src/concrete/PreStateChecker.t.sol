// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract PreStateCheckerTest is Test {
    PreStateChecker internal checker;
    MockScriptedAnswer internal first;
    MockScriptedAnswer internal second;

    function setUp() public {
        checker = new PreStateChecker();
        first = new MockScriptedAnswer();
        second = new MockScriptedAnswer();
        first.setAnswer(false, hex"0a0b");
        second.setAnswer(true, hex"0c0d");
    }

    function resultHash(bool success, bytes memory returnData) internal pure returns (bytes32) {
        return keccak256(abi.encode(success, returnData));
    }

    function hashedChecks() internal view returns (PreStateCheck[] memory) {
        PreStateCheck[] memory checks = new PreStateCheck[](2);
        checks[0] =
            PreStateCheck({target: address(first), data: hex"01", expectedResultHash: resultHash(true, hex"0a0b")});
        checks[1] =
            PreStateCheck({target: address(second), data: hex"02", expectedResultHash: resultHash(false, hex"0c0d")});
        return checks;
    }

    function expectMismatch(uint256 index, PreStateCheck memory expected, bytes32 actual) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                index,
                expected.target,
                expected.data,
                expected.expectedResultHash,
                actual
            )
        );
    }

    function testCheckNoChecksPasses() external view {
        checker.check(new PreStateCheck[](0));
    }

    function testCheckPassesWhenTargetsStillReturnAndRevertAsHashed() external view {
        checker.check(hashedChecks());
    }

    function testCheckRevertsWhenReturnDataChanges() external {
        PreStateCheck[] memory checks = hashedChecks();
        first.setAnswer(false, hex"0a0c");
        expectMismatch(0, checks[0], resultHash(true, hex"0a0c"));
        checker.check(checks);
    }

    function testCheckRevertsWhenReturningTargetNowRevertsWithSameBytes() external {
        PreStateCheck[] memory checks = hashedChecks();
        first.setAnswer(true, hex"0a0b");
        expectMismatch(0, checks[0], resultHash(false, hex"0a0b"));
        checker.check(checks);
    }

    function testCheckRevertsWhenRevertingTargetNowReturnsWithSameBytes() external {
        PreStateCheck[] memory checks = hashedChecks();
        second.setAnswer(false, hex"0c0d");
        expectMismatch(1, checks[1], resultHash(true, hex"0c0d"));
        checker.check(checks);
    }

    function testCheckRevertsWhenRevertDataChanges() external {
        PreStateCheck[] memory checks = hashedChecks();
        second.setAnswer(true, "");
        expectMismatch(1, checks[1], resultHash(false, ""));
        checker.check(checks);
    }

    function testCheckReportsFirstMismatchingIndex() external {
        PreStateCheck[] memory checks = hashedChecks();
        first.setAnswer(false, hex"ff");
        second.setAnswer(false, hex"ff");
        expectMismatch(0, checks[0], resultHash(true, hex"ff"));
        checker.check(checks);
    }

    function testCheckPassesIffHashMatches(bool reverts, bytes memory answer, bytes32 expectedResultHash) external {
        first.setAnswer(reverts, answer);
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] = PreStateCheck({target: address(first), data: hex"01", expectedResultHash: expectedResultHash});
        bytes32 actual = resultHash(!reverts, answer);
        if (actual != expectedResultHash) {
            expectMismatch(0, checks[0], actual);
        }
        checker.check(checks);
    }
}
