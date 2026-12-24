// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationForm, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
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
        return LibDeclaredState.plan(vm, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function declaredState(address rootSafe, Resource[] memory resources) internal view returns (DeclaredState memory) {
        Resource[] memory declared = new Resource[](resources.length + 1);
        for (uint256 i = 0; i < resources.length; i++) {
            declared[i] = resources[i];
        }
        declared[resources.length] = callsKind.declaringSafe("root safe", rootSafe);
        return DeclaredState({
            chainId: block.chainid, rootSafe: rootSafe, resources: declared, dataSources: new DataSource[](0)
        });
    }

    function declaredState() internal view returns (DeclaredState memory) {
        return declaredState(ROOT_SAFE);
    }

    function declaredState(address rootSafe) internal view returns (DeclaredState memory) {
        Observation[] memory firstObservations = new Observation[](2);
        firstObservations[0] =
            Observation({form: ObservationForm.StaticCall, target: address(returning), data: hex"01"});
        firstObservations[1] =
            Observation({form: ObservationForm.StaticCall, target: address(reverting), data: hex"02"});
        Observation[] memory lastObservations = new Observation[](1);
        lastObservations[0] = Observation({form: ObservationForm.StaticCall, target: address(reverting), data: hex"03"});
        PlannedCall[] memory transfer = new PlannedCall[](1);
        transfer[0] = PlannedCall({
            timelock: address(0),
            target: address(0xE),
            data: hex"",
            description: "t",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });

        Resource[] memory resources = new Resource[](3);
        resources[0] = echoKind.resource("first", firstObservations);
        resources[1] = callsKind.resource("unobserved", "", transfer);
        resources[2] = echoKind.resource("last", lastObservations);
        return declaredState(rootSafe, resources);
    }

    function testPlanNoObservationsIsNoChecks() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = callsKind.resource("a", "", new PlannedCall[](0));
        DeclaredStatePlan memory planned = this.externalPlan(declaredState(ROOT_SAFE, resources));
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
        assertEq(planned.calls[2].target, address(0xE));
        uint256[3] memory echoed = [uint256(0), 1, 3];
        for (uint256 i = 0; i < 3; i++) {
            PlannedCall memory echo = planned.calls[echoed[i]];
            (address rootSafe,, bytes memory data, bool success, bytes memory returnData) =
                abi.decode(echo.data, (address, bytes32, bytes, bool, bytes));
            assertEq(rootSafe, ROOT_SAFE);
            assertEq(planned.checks[i].target, echo.target);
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
        DeclaredState memory declared = declaredState(rootSafe);
        DeclaredStatePlan memory planned = this.externalPlan(declared);
        assertEq(planned.calls.length, 4);
        assertEq(planned.calls[2].target, address(0xE));
        uint256[3] memory echoed = [uint256(0), 1, 3];
        for (uint256 i = 0; i < 3; i++) {
            (address passed,,,,) = abi.decode(planned.calls[echoed[i]].data, (address, bytes32, bytes, bool, bytes));
            assertEq(passed, rootSafe);
        }
    }

    function externalPlanSalted(DeclaredState memory declared, bytes32 batchSalt)
        external
        view
        returns (DeclaredStatePlan memory)
    {
        return LibDeclaredState.plan(vm, declared, batchSalt);
    }

    function testPlanPassesTheBatchSaltToEveryKind(bytes32 batchSalt) external view {
        DeclaredStatePlan memory planned = this.externalPlanSalted(declaredState(), batchSalt);
        uint256[3] memory echoed = [uint256(0), 1, 3];
        for (uint256 i = 0; i < 3; i++) {
            (, bytes32 passed,,,) = abi.decode(planned.calls[echoed[i]].data, (address, bytes32, bytes, bool, bytes));
            assertEq(passed, batchSalt);
        }
    }

    function testPlanChecksExcludeStorageReads(bytes32 slot, bytes32 value) external {
        vm.store(address(returning), slot, value);
        Observation[] memory observations = new Observation[](3);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(returning), data: hex"01"});
        observations[1] =
            Observation({form: ObservationForm.StorageRead, target: address(returning), data: abi.encode(slot)});
        observations[2] = Observation({form: ObservationForm.StaticCall, target: address(reverting), data: hex"03"});
        Resource[] memory resources = new Resource[](1);
        resources[0] = echoKind.resource("mixed", observations);

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(ROOT_SAFE, resources));

        assertEq(planned.checks.length, 2);
        assertEq(planned.checks[0].target, address(returning));
        assertEq(planned.checks[0].data, hex"01");
        assertEq(planned.checks[1].target, address(reverting));
        assertEq(planned.checks[1].data, hex"03");
        assertEq(planned.checks[1].expectedResultHash, keccak256(abi.encode(false, hex"bb")));

        assertEq(planned.calls.length, 3);
        (,, bytes memory data, bool success, bytes memory returnData) =
            abi.decode(planned.calls[1].data, (address, bytes32, bytes, bool, bytes));
        assertEq(planned.calls[1].target, address(returning));
        assertEq(data, abi.encode(slot));
        assertTrue(success);
        assertEq(returnData, abi.encode(value));
    }

    function testPlanOnlyStorageReadsIsNoChecks() external view {
        Observation[] memory observations = new Observation[](2);
        observations[0] =
            Observation({form: ObservationForm.StorageRead, target: address(returning), data: abi.encode(bytes32(0))});
        observations[1] =
            Observation({form: ObservationForm.StorageRead, target: address(reverting), data: abi.encode(bytes32(0))});
        Resource[] memory resources = new Resource[](2);
        resources[0] = echoKind.resource("reads", observations);
        resources[1] = echoKind.resource("more reads", observations);

        DeclaredStatePlan memory planned = this.externalPlan(declaredState(ROOT_SAFE, resources));
        assertEq(planned.calls.length, 4);
        assertEq(planned.checks.length, 0);
    }
}
