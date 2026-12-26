// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    ExpectedCall,
    Observation,
    ObservationForm,
    PlannedCall,
    Resource
} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {ReadDeclaration, ReadResourceKind} from "../../../src/concrete/kind/ReadResourceKind.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract LibDeclaredStatePlanExpectationsTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    bytes internal constant FIRST_CALL = hex"0a0b0c0d01";
    bytes internal constant SECOND_CALL = hex"0a0b0c0d02";
    bytes internal constant FIRST_ANSWER = hex"aa01";
    bytes internal constant SECOND_ANSWER = hex"aa02";
    bytes internal constant OTHER_ANSWER = hex"ff";

    ReadResourceKind internal readKind;
    MockObservationEchoResourceKind internal echoKind;
    MockPlannedCallsResourceKind internal callsKind;
    MockScriptedAnswer internal first;
    MockScriptedAnswer internal second;

    function setUp() public {
        readKind = new ReadResourceKind();
        echoKind = new MockObservationEchoResourceKind();
        callsKind = new MockPlannedCallsResourceKind();
        first = new MockScriptedAnswer();
        second = new MockScriptedAnswer();
    }

    function externalPlan(DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function read(string memory label, MockScriptedAnswer target, bytes memory data, bytes memory answer)
        internal
        view
        returns (Resource memory)
    {
        return readKind.resource(label, ReadDeclaration({target: address(target), data: data, answer: answer}));
    }

    function change() internal view returns (Resource memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: address(0xE),
            data: hex"e0",
            description: "change",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        return callsKind.resource("change", "", calls);
    }

    function declaredState(Resource[] memory resources) internal view returns (DeclaredState memory) {
        Resource[] memory declared = new Resource[](resources.length + 1);
        for (uint256 i = 0; i < resources.length; i++) {
            declared[i] = resources[i];
        }
        declared[resources.length] = callsKind.declaringSafe("root safe", ROOT_SAFE);
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: declared, dataSources: new DataSource[](0)
        });
    }

    function oneRead() internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = read("first read", first, FIRST_CALL, FIRST_ANSWER);
        return declaredState(resources);
    }

    function twoReads(bool withCall) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](withCall ? 3 : 2);
        resources[0] = read("first read", first, FIRST_CALL, FIRST_ANSWER);
        resources[1] = read("second read", second, SECOND_CALL, SECOND_ANSWER);
        if (withCall) resources[2] = change();
        return declaredState(resources);
    }

    function twoReadsExpectations() internal view returns (PreStateCheck[] memory) {
        PreStateCheck[] memory expectations = new PreStateCheck[](2);
        expectations[0] = PreStateCheck({
            target: address(first), data: FIRST_CALL, expectedResultHash: keccak256(abi.encode(true, FIRST_ANSWER))
        });
        expectations[1] = PreStateCheck({
            target: address(second), data: SECOND_CALL, expectedResultHash: keccak256(abi.encode(true, SECOND_ANSWER))
        });
        return expectations;
    }

    function twoReadsDescriptions() internal pure returns (string[] memory) {
        string[] memory descriptions = new string[](2);
        descriptions[0] = "first read answers 0xaa01";
        descriptions[1] = "second read answers 0xaa02";
        return descriptions;
    }

    function assertCheck(PreStateCheck memory actual, address target, bytes memory data, bytes32 hash) internal pure {
        assertEq(actual.target, target);
        assertEq(actual.data, data);
        assertEq(actual.expectedResultHash, hash);
    }

    function testPlanExpectationsAreEveryStatedExpectationInDeclarationOrder() external view {
        Observation[] memory observations = new Observation[](3);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(first), data: hex"01"});
        observations[1] = Observation({
            form: ObservationForm.Expectation,
            target: address(second),
            data: abi.encode(ExpectedCall({data: hex"e1e1e1e1", answer: hex"e1"}))
        });
        observations[2] = Observation({
            form: ObservationForm.Expectation,
            target: address(first),
            data: abi.encode(ExpectedCall({data: hex"e2e2e2e2", answer: hex"e2"}))
        });
        Resource[] memory resources = new Resource[](4);
        resources[0] = read("first read", first, FIRST_CALL, FIRST_ANSWER);
        resources[1] = change();
        resources[2] = echoKind.resource("echo", observations);
        resources[3] = read("last read", second, SECOND_CALL, SECOND_ANSWER);

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(resources));

        assertEq(planned.expectations.length, 4);
        assertCheck(planned.expectations[0], address(first), FIRST_CALL, keccak256(abi.encode(true, FIRST_ANSWER)));
        assertCheck(planned.expectations[1], address(second), hex"e1e1e1e1", keccak256(abi.encode(true, hex"e1")));
        assertCheck(planned.expectations[2], address(first), hex"e2e2e2e2", keccak256(abi.encode(true, hex"e2")));
        assertCheck(planned.expectations[3], address(second), SECOND_CALL, keccak256(abi.encode(true, SECOND_ANSWER)));
        assertEq(planned.expectationDescriptions.length, 4);
        assertEq(planned.expectationDescriptions[0], "first read answers 0xaa01");
        assertEq(planned.expectationDescriptions[1], "echo");
        assertEq(planned.expectationDescriptions[2], "echo");
        assertEq(planned.expectationDescriptions[3], "last read answers 0xaa02");
    }

    function testPlanWithoutExpectationsHasNoExpectationsAndNoDescriptions() external view {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(first), data: hex"01"});
        Resource[] memory resources = new Resource[](2);
        resources[0] = echoKind.resource("echo", observations);
        resources[1] = change();

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(resources));

        assertEq(planned.expectations.length, 0);
        assertEq(planned.expectationDescriptions.length, 0);
        assertEq(planned.checks.length, 1);
    }

    function testPlanExpectationHashIsTheCheckersHashOfSuccessAndTheStatedAnswer(
        bytes memory answer,
        bytes memory chainAnswer
    ) external {
        vm.assume(answer.length > 0);
        first.setAnswer(false, chainAnswer);
        Resource[] memory resources = new Resource[](2);
        resources[0] = read("first read", first, FIRST_CALL, answer);
        resources[1] = change();

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(resources));

        assertEq(planned.expectations.length, 1);
        assertCheck(planned.expectations[0], address(first), FIRST_CALL, keccak256(abi.encode(true, answer)));

        PreStateChecker checker = new PreStateChecker();
        first.setAnswer(false, answer);
        checker.check(planned.expectations);
        first.setAnswer(true, answer);
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                0,
                address(first),
                FIRST_CALL,
                keccak256(abi.encode(true, answer)),
                keccak256(abi.encode(false, answer))
            )
        );
        checker.check(planned.expectations);
    }

    function testPlanExpectationsAreTheSameWhateverTheChainAnswers(
        bool firstReverts,
        bytes memory firstAnswer,
        bool secondReverts,
        bytes memory secondAnswer
    ) external {
        first.setAnswer(firstReverts, firstAnswer);
        second.setAnswer(secondReverts, secondAnswer);

        DeclaredStatePlan memory planned = this.externalPlan(twoReads(true));

        assertEq(abi.encode(planned.expectations), abi.encode(twoReadsExpectations()));
        assertEq(planned.expectationDescriptions, twoReadsDescriptions());
    }

    function testPlanChecksExcludeExpectations() external {
        first.setAnswer(false, hex"aa");
        second.setAnswer(true, hex"bb");
        Observation[] memory observations = new Observation[](3);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(first), data: hex"01"});
        observations[1] = Observation({
            form: ObservationForm.Expectation,
            target: address(second),
            data: abi.encode(ExpectedCall({data: hex"e1e1e1e1", answer: hex"e1"}))
        });
        observations[2] = Observation({form: ObservationForm.StaticCall, target: address(second), data: hex"03"});
        Resource[] memory resources = new Resource[](2);
        resources[0] = echoKind.resource("echo", observations);
        resources[1] = read("first read", first, FIRST_CALL, FIRST_ANSWER);

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(resources));

        assertEq(planned.checks.length, 2);
        assertCheck(planned.checks[0], address(first), hex"01", keccak256(abi.encode(true, hex"aa")));
        assertCheck(planned.checks[1], address(second), hex"03", keccak256(abi.encode(false, hex"bb")));
        assertEq(planned.expectations.length, 2);
    }

    function testPlanOfExpectationsAloneHasNoChecks() external view {
        DeclaredStatePlan memory planned = this.externalPlan(twoReads(true));
        assertEq(planned.checks.length, 0);
        assertEq(planned.expectations.length, 2);
    }

    function testPlanWithCallsDoesNotRefuseAnUnmetExpectation() external {
        first.setAnswer(false, OTHER_ANSWER);
        second.setAnswer(true, SECOND_ANSWER);

        DeclaredStatePlan memory planned = this.externalPlan(twoReads(true));

        assertEq(planned.calls.length, 1);
        assertEq(planned.calls[0].target, address(0xE));
        assertEq(planned.calls[0].data, hex"e0");
        assertEq(planned.calls[0].description, "change");
        assertEq(abi.encode(planned.expectations), abi.encode(twoReadsExpectations()));
        assertEq(planned.expectationDescriptions, twoReadsDescriptions());
    }

    function testPlanWithNoCallsRevertsExpectationUnmetNamingTheLabelAndTheChainsAnswer(bytes memory chainAnswer)
        external
    {
        vm.assume(keccak256(chainAnswer) != keccak256(FIRST_ANSWER));
        first.setAnswer(false, chainAnswer);
        DeclaredState memory declared = oneRead();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "first read",
                address(first),
                FIRST_CALL,
                FIRST_ANSWER,
                true,
                chainAnswer
            )
        );
        this.externalPlan(declared);
    }

    function testPlanWithNoCallsRevertsExpectationUnmetForTheFirstUnmetExpectation() external {
        first.setAnswer(false, OTHER_ANSWER);
        second.setAnswer(false, OTHER_ANSWER);
        DeclaredState memory declared = twoReads(false);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "first read",
                address(first),
                FIRST_CALL,
                FIRST_ANSWER,
                true,
                OTHER_ANSWER
            )
        );
        this.externalPlan(declared);

        first.setAnswer(false, FIRST_ANSWER);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "second read",
                address(second),
                SECOND_CALL,
                SECOND_ANSWER,
                true,
                OTHER_ANSWER
            )
        );
        this.externalPlan(declared);
    }

    function testPlanWithNoCallsRevertsExpectationUnmetWhenTheReadReverts(bytes memory revertData) external {
        first.setAnswer(true, revertData);
        DeclaredState memory declared = oneRead();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "first read",
                address(first),
                FIRST_CALL,
                FIRST_ANSWER,
                false,
                revertData
            )
        );
        this.externalPlan(declared);
    }

    function testPlanWithNoCallsRevertsExpectationUnmetWhenTheAnswerComesBackAsRevertData() external {
        first.setAnswer(true, FIRST_ANSWER);
        DeclaredState memory declared = oneRead();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "first read",
                address(first),
                FIRST_CALL,
                FIRST_ANSWER,
                false,
                FIRST_ANSWER
            )
        );
        this.externalPlan(declared);
    }

    function testPlanWithNoCallsAcceptsMetExpectations() external {
        first.setAnswer(false, FIRST_ANSWER);
        second.setAnswer(false, SECOND_ANSWER);

        DeclaredStatePlan memory planned = this.externalPlan(twoReads(false));

        assertEq(planned.calls.length, 0);
        assertEq(planned.checks.length, 0);
        assertEq(abi.encode(planned.expectations), abi.encode(twoReadsExpectations()));
        assertEq(planned.expectationDescriptions, twoReadsDescriptions());
    }

    function testDeployedCheckerPassesThePlansExpectationsIffEveryOneIsMet() external {
        DeclaredStatePlan memory planned = this.externalPlan(twoReads(true));
        PreStateChecker checker = new PreStateChecker();

        first.setAnswer(false, FIRST_ANSWER);
        second.setAnswer(false, SECOND_ANSWER);
        checker.check(planned.expectations);

        second.setAnswer(false, OTHER_ANSWER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                1,
                address(second),
                SECOND_CALL,
                keccak256(abi.encode(true, SECOND_ANSWER)),
                keccak256(abi.encode(true, OTHER_ANSWER))
            )
        );
        checker.check(planned.expectations);

        first.setAnswer(false, OTHER_ANSWER);
        second.setAnswer(false, SECOND_ANSWER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                0,
                address(first),
                FIRST_CALL,
                keccak256(abi.encode(true, FIRST_ANSWER)),
                keccak256(abi.encode(true, OTHER_ANSWER))
            )
        );
        checker.check(planned.expectations);

        second.setAnswer(false, OTHER_ANSWER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                0,
                address(first),
                FIRST_CALL,
                keccak256(abi.encode(true, FIRST_ANSWER)),
                keccak256(abi.encode(true, OTHER_ANSWER))
            )
        );
        checker.check(planned.expectations);

        first.setAnswer(false, FIRST_ANSWER);
        second.setAnswer(true, SECOND_ANSWER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                1,
                address(second),
                SECOND_CALL,
                keccak256(abi.encode(true, SECOND_ANSWER)),
                keccak256(abi.encode(false, SECOND_ANSWER))
            )
        );
        checker.check(planned.expectations);
    }
}
