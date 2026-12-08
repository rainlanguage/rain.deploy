// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Initializable} from "@openzeppelin-contracts-5.7.0/proxy/utils/Initializable.sol";
import {Clones} from "@openzeppelin-contracts-5.7.0/proxy/Clones.sol";
import {
    CallOrdering,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {
    CloneInitialisationDeclaration,
    CloneInitialisationResourceKind
} from "../../../../src/concrete/kind/CloneInitialisationResourceKind.sol";
import {MockInitializable} from "../../../concrete/MockInitializable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract CloneInitialisationResourceKindTest is Test {
    uint256 internal constant VALUE = 7;
    address internal constant ROOT = address(0xA0);

    CloneInitialisationResourceKind internal kind;
    MockInitializable internal clone;

    function setUp() public {
        kind = new CloneInitialisationResourceKind();
        clone = MockInitializable(Clones.clone(address(new MockInitializable())));
    }

    function declaration(address target) internal pure returns (CloneInitialisationDeclaration memory) {
        return CloneInitialisationDeclaration({
            target: target,
            initializeCall: abi.encodeCall(MockInitializable.initialize, (VALUE)),
            probeCall: abi.encodeCall(MockInitializable.value, ()),
            initialisedResult: abi.encode(true, abi.encode(VALUE))
        });
    }

    function data(address target) internal pure returns (bytes memory) {
        return abi.encode(declaration(target));
    }

    function planObserved(bytes memory encoded) internal view returns (PlannedCall[] memory) {
        return kind.plan(ROOT, "clone", encoded, LibDeclaredState.observe(kind.observe(encoded)));
    }

    function result(bool success, bytes memory returnData) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            target: address(clone),
            data: abi.encodeCall(MockInitializable.value, ()),
            success: success,
            returnData: returnData
        });
        return results;
    }

    function initDescription() internal view returns (string memory) {
        return string.concat("initialise clone at ", vm.toLowercase(vm.toString(address(clone))));
    }

    function assertInitCall(PlannedCall[] memory calls) internal view {
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Init));
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(clone));
        assertEq(calls[0].data, abi.encodeCall(MockInitializable.initialize, (VALUE)));
        assertEq(calls[0].description, initDescription());
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("clone", declaration(address(clone)));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "clone");
        assertEq(resource.data, data(address(clone)));
    }

    function testNameIsCloneInitialisation() external view {
        assertEq(kind.name(), "clone-initialisation");
    }

    function testObserveIsTheProbeCallOnTarget() external view {
        Observation[] memory observations = kind.observe(data(address(clone)));
        assertEq(observations.length, 1);
        assertEq(observations[0].target, address(clone));
        assertEq(observations[0].data, abi.encodeCall(MockInitializable.value, ()));
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0))), "zero target");
    }

    function testCheckRefusesInitializeCallShorterThanASelector() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbcc";
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckRefusesProbeCallShorterThanASelector() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.probeCall = hex"aabbcc";
        assertEq(kind.check(abi.encode(d)), "no probe call");
    }

    function testCheckReasonOrderIsTargetThenInitializeThenProbe() external view {
        CloneInitialisationDeclaration memory d = declaration(address(0));
        d.initializeCall = "";
        d.probeCall = "";
        assertEq(kind.check(abi.encode(d)), "zero target");
        d.target = address(clone);
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckAcceptsFourByteCalls() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbccdd";
        d.probeCall = hex"aabbccdd";
        assertEq(kind.check(abi.encode(d)), "");
    }

    function testPlanUninitialisedCloneInitialises() external view {
        assertInitCall(planObserved(data(address(clone))));
    }

    function testPlannedInitConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved(data(address(clone)));
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(clone.value(), VALUE);
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlanInitialisedResultMatchPlansNoCalls() external view {
        assertEq(kind.plan(ROOT, "clone", data(address(clone)), result(true, abi.encode(VALUE))).length, 0);
    }

    function testPlanSuccessWithOtherReturnDataInitialises() external view {
        assertInitCall(kind.plan(ROOT, "clone", data(address(clone)), result(true, abi.encode(VALUE + 1))));
    }

    function testPlanRevertedProbeInitialises(bytes memory returnData) external view {
        assertInitCall(kind.plan(ROOT, "clone", data(address(clone)), result(false, returnData)));
    }

    function testPlanDeclaredRevertResultPlansNoCallsOnlyForThatRevert() external view {
        bytes memory revertData = abi.encodeWithSelector(Initializable.InvalidInitialization.selector);
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initialisedResult = abi.encode(false, revertData);
        assertEq(kind.plan(ROOT, "clone", abi.encode(d), result(false, revertData)).length, 0);
        assertEq(kind.plan(ROOT, "clone", abi.encode(d), result(true, revertData)).length, 1);
        assertEq(kind.plan(ROOT, "clone", abi.encode(d), result(false, "")).length, 1);
    }

    function testPlanRevertingProbeTargetInitialises() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        PlannedCall[] memory calls = planObserved(data(address(reverting)));
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Init));
        assertEq(calls[0].target, address(reverting));
    }

    function testDescribeIsInitDescription() external view {
        assertEq(kind.describe("clone", data(address(clone))), initDescription());
    }

    function testEmitJsonIsChecksummedTargetAndHexCalls() external view {
        assertEq(
            kind.emitJson(data(address(clone))),
            string.concat(
                "\"target\":\"",
                vm.toString(address(clone)),
                "\",\"initializeCall\":\"",
                vm.toString(abi.encodeCall(MockInitializable.initialize, (VALUE))),
                "\",\"probeCall\":\"",
                vm.toString(abi.encodeCall(MockInitializable.value, ())),
                "\",\"initialisedResult\":\"",
                vm.toString(abi.encode(true, abi.encode(VALUE))),
                "\""
            )
        );
    }
}
