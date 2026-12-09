// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {CallOrdering, Observation, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {IPreStateChecker} from "../../../src/interface/IPreStateChecker.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract LibDeclaredStatePlanChecksTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    MockObservationEchoResourceKind internal echoKind;
    MockPlannedCallsResourceKind internal callsKind;
    MockScriptedAnswer internal returning;
    MockScriptedAnswer internal reverting;

    function setUp() public {
        echoKind = new MockObservationEchoResourceKind();
        callsKind = new MockPlannedCallsResourceKind();
        returning = new MockScriptedAnswer();
        reverting = new MockScriptedAnswer();
        returning.setAnswer(false, hex"aa");
        reverting.setAnswer(true, hex"bb");
    }

    function externalPlan(DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(declared);
    }

    function declaredState() internal view returns (DeclaredState memory) {
        Observation[] memory firstObservations = new Observation[](2);
        firstObservations[0] = Observation({target: address(returning), data: hex"01"});
        firstObservations[1] = Observation({target: address(reverting), data: hex"02"});
        Observation[] memory lastObservations = new Observation[](1);
        lastObservations[0] = Observation({target: address(reverting), data: hex"03"});
        PlannedCall[] memory transfer = new PlannedCall[](1);
        transfer[0] = PlannedCall({
            ordering: CallOrdering.Transfer, timelock: address(0), target: address(0xE), data: hex"", description: "t"
        });

        Resource[] memory resources = new Resource[](3);
        resources[0] = echoKind.resource("first", firstObservations);
        resources[1] = callsKind.resource("unobserved", "", transfer);
        resources[2] = echoKind.resource("last", lastObservations);
        return DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources});
    }

    function testPlanNoObservationsIsNoChecks() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = callsKind.resource("a", "", new PlannedCall[](0));
        DeclaredStatePlan memory planned =
            this.externalPlan(DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources}));
        assertEq(planned.checks.length, 0);
    }

    function testPlanChecksAreEveryObservationInDeclarationOrder() external view {
        DeclaredStatePlan memory planned = this.externalPlan(declaredState());
        assertEq(planned.checks.length, 3);
        assertEq(planned.checks[0].target, address(returning));
        assertEq(planned.checks[0].data, hex"01");
        assertEq(planned.checks[0].expectedResultHash, keccak256(abi.encode(true, hex"aa")));
        assertEq(planned.checks[1].target, address(reverting));
        assertEq(planned.checks[1].data, hex"02");
        assertEq(planned.checks[1].expectedResultHash, keccak256(abi.encode(false, hex"bb")));
        assertEq(planned.checks[2].target, address(reverting));
        assertEq(planned.checks[2].data, hex"03");
        assertEq(planned.checks[2].expectedResultHash, keccak256(abi.encode(false, hex"bb")));
    }

    function testPlanChecksAreTheResultsTheCallsWerePlannedFrom() external view {
        DeclaredStatePlan memory planned = this.externalPlan(declaredState());
        assertEq(planned.calls.length, 4);
        assertEq(planned.calls[3].target, address(0xE));
        for (uint256 i = 0; i < 3; i++) {
            (address rootSafe, bytes memory data, bool success, bytes memory returnData) =
                abi.decode(planned.calls[i].data, (address, bytes, bool, bytes));
            assertEq(rootSafe, ROOT_SAFE);
            assertEq(planned.checks[i].target, planned.calls[i].target);
            assertEq(planned.checks[i].data, data);
            assertEq(planned.checks[i].expectedResultHash, keccak256(abi.encode(success, returnData)));
        }
    }

    function testPlanChecksPassUntilAnObservedAnswerChanges() external {
        PreStateChecker checker = new PreStateChecker();
        DeclaredStatePlan memory planned = this.externalPlan(declaredState());
        checker.check(planned.checks);

        reverting.setAnswer(false, hex"bb");
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                1,
                address(reverting),
                hex"02",
                keccak256(abi.encode(false, hex"bb")),
                keccak256(abi.encode(true, hex"bb"))
            )
        );
        checker.check(planned.checks);
    }

    function testPlanPassesTheDeclaredRootSafeToEveryKind(address rootSafe) external view {
        vm.assume(rootSafe != address(0));
        DeclaredState memory declared = declaredState();
        declared.rootSafe = rootSafe;
        DeclaredStatePlan memory planned = this.externalPlan(declared);
        assertEq(planned.calls.length, 4);
        for (uint256 i = 0; i < 3; i++) {
            (address passed,,,) = abi.decode(planned.calls[i].data, (address, bytes, bool, bytes));
            assertEq(passed, rootSafe);
        }
    }
}
