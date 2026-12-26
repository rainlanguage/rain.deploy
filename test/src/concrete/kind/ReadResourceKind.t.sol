// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    Declared,
    ExpectedCall,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {ReadDeclaration, ReadResourceKind} from "../../../../src/concrete/kind/ReadResourceKind.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract ReadResourceKindTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    bytes32 internal constant BATCH_SALT = keccak256("salt");

    address internal constant TEXT_TARGET = 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed;
    bytes internal constant CALL = hex"5c60da1b";
    bytes internal constant ANSWER = hex"000000000000000000000000000000000000000000000000000000000000c0de";
    bytes internal constant OTHER_ANSWER = hex"000000000000000000000000000000000000000000000000000000000000beef";

    ReadResourceKind internal kind;
    MockScriptedAnswer internal target;

    function setUp() public {
        kind = new ReadResourceKind();
        target = new MockScriptedAnswer();
    }

    function data(address targetAddress, bytes memory call, bytes memory answer) internal pure returns (bytes memory) {
        return abi.encode(ReadDeclaration({target: targetAddress, data: call, answer: answer}));
    }

    function assumeUndeployed(address account) internal view {
        vm.assume(account != address(0));
        vm.assume(account.code.length == 0);
    }

    function planOfLiveRead() internal view returns (PlannedCall[] memory) {
        bytes memory declaration = data(address(target), CALL, ANSWER);
        return kind.plan(
            ROOT_SAFE,
            BATCH_SALT,
            "vault-read",
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource =
            kind.resource("vault-read", ReadDeclaration({target: address(target), data: CALL, answer: ANSWER}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault-read");
        assertEq(resource.data, data(address(target), CALL, ANSWER));
    }

    function testNameIsRead() external view {
        assertEq(kind.name(), "read");
    }

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory declared = kind.declares(anyData);
        assertEq(declared.safe, address(0));
        assertEq(declared.timelock, address(0));
    }

    function testObserveIsOneExpectationOfTheDeclaredCallAndAnswer(
        address targetAddress,
        bytes memory call,
        bytes memory answer
    ) external view {
        Observation[] memory observations = kind.observe(data(targetAddress, call, answer));
        assertEq(observations.length, 1);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.Expectation));
        assertEq(observations[0].target, targetAddress);
        assertEq(observations[0].data, abi.encode(ExpectedCall({data: call, answer: answer})));
    }

    function testPlanIsEmptyWhateverTheReadAnswers() external {
        target.setAnswer(false, ANSWER);
        assertEq(planOfLiveRead().length, 0);

        target.setAnswer(false, OTHER_ANSWER);
        assertEq(planOfLiveRead().length, 0);

        target.setAnswer(false, "");
        assertEq(planOfLiveRead().length, 0);

        target.setAnswer(true, ANSWER);
        assertEq(planOfLiveRead().length, 0);
    }

    function testPlanIsEmptyForAnyObservationResult(
        address rootSafe,
        bytes32 batchSalt,
        string memory label,
        address targetAddress,
        bytes memory call,
        bytes memory answer,
        bool success,
        bytes memory returnData
    ) external view {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            form: ObservationForm.Expectation,
            target: targetAddress,
            data: abi.encode(ExpectedCall({data: call, answer: answer})),
            success: success,
            returnData: returnData
        });
        assertEq(
            kind.plan(rootSafe, batchSalt, label, data(targetAddress, call, answer), new bytes[](0), results).length, 0
        );
    }

    function testCheckRefusesZeroTarget(bytes memory call, bytes memory answer) external view {
        assertEq(kind.check(data(address(0), call, answer)), "zero target");
    }

    function testCheckRefusesCallShorterThanASelector(bytes memory call, bytes memory answer) external view {
        vm.assume(call.length < 4);
        assertEq(kind.check(data(address(target), call, answer)), "call shorter than a selector");
    }

    function testCheckRefusesCallShorterThanASelectorBeforeReadingTargetCode(address undeployed) external view {
        assumeUndeployed(undeployed);
        assertEq(kind.check(data(undeployed, hex"5c60da", ANSWER)), "call shorter than a selector");
    }

    function testCheckAcceptsACallOfExactlyASelector() external view {
        assertEq(CALL.length, 4);
        assertEq(kind.check(data(address(target), CALL, ANSWER)), "");
    }

    function testCheckRefusesEmptyAnswer(bytes memory call) external view {
        vm.assume(call.length >= 4);
        assertEq(kind.check(data(address(target), call, "")), "empty answer");
    }

    function testCheckRefusesEmptyAnswerBeforeReadingTargetCode(address undeployed) external view {
        assumeUndeployed(undeployed);
        assertEq(kind.check(data(undeployed, CALL, "")), "empty answer");
    }

    function testCheckRevertsReadTargetNotDeployedForTargetWithoutCode(
        address undeployed,
        bytes memory call,
        bytes memory answer
    ) external {
        assumeUndeployed(undeployed);
        vm.assume(call.length >= 4);
        vm.assume(answer.length > 0);
        vm.expectRevert(abi.encodeWithSelector(ReadResourceKind.ReadTargetNotDeployed.selector, undeployed));
        kind.check(data(undeployed, call, answer));
    }

    function testCheckRevertsReadTargetNotDeployedAfterCodeIsRemoved() external {
        assertEq(kind.check(data(address(target), CALL, ANSWER)), "");
        vm.etch(address(target), "");
        vm.expectRevert(abi.encodeWithSelector(ReadResourceKind.ReadTargetNotDeployed.selector, address(target)));
        kind.check(data(address(target), CALL, ANSWER));
    }

    function testCheckAcceptsADeployedTargetWhoseReadDoesNotYetAnswer() external {
        target.setAnswer(false, OTHER_ANSWER);
        (bool success, bytes memory returnData) = address(target).staticcall(CALL);
        assertTrue(success);
        assertEq(returnData, OTHER_ANSWER);
        assertEq(kind.check(data(address(target), CALL, ANSWER)), "");

        target.setAnswer(true, "not yet");
        (success, returnData) = address(target).staticcall(CALL);
        assertFalse(success);
        assertEq(returnData, "not yet");
        assertEq(kind.check(data(address(target), CALL, ANSWER)), "");
    }

    function testDescribeIsLabelAnswersHexAnswer() external view {
        assertEq(
            kind.describe("vault-read", data(TEXT_TARGET, CALL, ANSWER)),
            "vault-read answers 0x000000000000000000000000000000000000000000000000000000000000c0de"
        );
        assertEq(kind.describe("flag", data(TEXT_TARGET, CALL, hex"00ff01")), "flag answers 0x00ff01");
    }

    function testEmitJsonIsChecksummedTargetThenCallThenAnswer() external view {
        assertEq(
            kind.emitJson(data(TEXT_TARGET, hex"5c60da1b00ab", hex"00c0de")),
            "\"target\":\"0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\",\"data\":\"0x5c60da1b00ab\",\"answer\":\"0x00c0de\""
        );
    }
}
