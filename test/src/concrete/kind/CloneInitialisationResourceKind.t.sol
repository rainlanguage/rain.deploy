// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Initializable} from "@openzeppelin-contracts-5.7.0/proxy/utils/Initializable.sol";
import {Clones} from "@openzeppelin-contracts-5.7.0/proxy/Clones.sol";
import {
    CallOrdering,
    IResourceKind,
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

    function initializeCall() internal pure returns (bytes memory) {
        return abi.encodeCall(MockInitializable.initialize, (VALUE));
    }

    function declaration(address target) internal pure returns (CloneInitialisationDeclaration memory) {
        return CloneInitialisationDeclaration({target: target, initializeCall: initializeCall()});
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
            target: address(clone), data: initializeCall(), success: success, returnData: returnData
        });
        return results;
    }

    function invalidInitialization() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(Initializable.InvalidInitialization.selector);
    }

    function expectObservationReverted(bytes memory returnData) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, address(clone), initializeCall(), returnData
            )
        );
    }

    function initDescription() internal view returns (string memory) {
        return string.concat("initialise clone at ", vm.toLowercase(vm.toString(address(clone))));
    }

    function assertInitCall(PlannedCall[] memory calls) internal view {
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Init));
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(clone));
        assertEq(calls[0].data, initializeCall());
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

    function testObserveIsTheInitializeCallOnTarget() external view {
        Observation[] memory observations = kind.observe(data(address(clone)));
        assertEq(observations.length, 1);
        assertEq(observations[0].target, address(clone));
        assertEq(observations[0].data, initializeCall());
    }

    function testObservingAnUninitialisedCloneRevertsEmptyAndWritesNothing() external view {
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(data(address(clone))));
        assertFalse(results[0].success);
        assertEq(results[0].returnData, "");
        assertEq(clone.value(), 0);
    }

    function testObservingAnInitialisedCloneRevertsInvalidInitialization() external {
        clone.initialize(VALUE);
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(data(address(clone))));
        assertFalse(results[0].success);
        assertEq(results[0].returnData, invalidInitialization());
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0))), "zero target");
    }

    function testCheckRefusesInitializeCallShorterThanASelector() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbcc";
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckReasonOrderIsTargetThenInitialize() external view {
        CloneInitialisationDeclaration memory d = declaration(address(0));
        d.initializeCall = "";
        assertEq(kind.check(abi.encode(d)), "zero target");
        d.target = address(clone);
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckAcceptsFourByteCall() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbccdd";
        assertEq(kind.check(abi.encode(d)), "");
    }

    function testPlanUninitialisedCloneInitialises() external view {
        assertInitCall(planObserved(data(address(clone))));
    }

    function testPlanInitialisedClonePlansNoCalls() external {
        clone.initialize(VALUE);
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlannedInitConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved(data(address(clone)));
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(clone.value(), VALUE);
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlanInvalidInitializationRevertPlansNoCalls() external view {
        assertEq(kind.plan(ROOT, "clone", data(address(clone)), result(false, invalidInitialization())).length, 0);
    }

    function testPlanEmptyRevertInitialises() external view {
        assertInitCall(kind.plan(ROOT, "clone", data(address(clone)), result(false, "")));
    }

    function testPlanSuccessRaisesObservationReverted(bytes memory returnData) external {
        ObservationResult[] memory results = result(true, returnData);
        expectObservationReverted(returnData);
        kind.plan(ROOT, "clone", data(address(clone)), results);
    }

    function testPlanSuccessWithInvalidInitializationDataRaisesObservationReverted() external {
        ObservationResult[] memory results = result(true, invalidInitialization());
        expectObservationReverted(invalidInitialization());
        kind.plan(ROOT, "clone", data(address(clone)), results);
    }

    function testPlanOtherRevertRaisesObservationReverted(bytes memory returnData) external {
        vm.assume(returnData.length > 0);
        vm.assume(keccak256(returnData) != keccak256(invalidInitialization()));
        ObservationResult[] memory results = result(false, returnData);
        expectObservationReverted(returnData);
        kind.plan(ROOT, "clone", data(address(clone)), results);
    }

    function testPlanInvalidInitializationWithTrailingBytesRaisesObservationReverted(bytes memory tail) external {
        vm.assume(tail.length > 0);
        bytes memory returnData = bytes.concat(invalidInitialization(), tail);
        ObservationResult[] memory results = result(false, returnData);
        expectObservationReverted(returnData);
        kind.plan(ROOT, "clone", data(address(clone)), results);
    }

    function testPlanTruncatedInvalidInitializationRaisesObservationReverted() external {
        bytes memory returnData = abi.encodePacked(bytes3(Initializable.InvalidInitialization.selector));
        ObservationResult[] memory results = result(false, returnData);
        expectObservationReverted(returnData);
        kind.plan(ROOT, "clone", data(address(clone)), results);
    }

    function testPlanRevertingTargetRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declared = data(address(reverting));
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declared));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, address(reverting), initializeCall(), hex"c0ffee"
            )
        );
        kind.plan(ROOT, "clone", declared, results);
    }

    function testDescribeIsInitDescription() external view {
        assertEq(kind.describe("clone", data(address(clone))), initDescription());
    }

    function testEmitJsonIsChecksummedTargetAndHexInitializeCall() external view {
        assertEq(
            kind.emitJson(data(address(clone))),
            string.concat(
                "\"target\":\"",
                vm.toString(address(clone)),
                "\",\"initializeCall\":\"",
                vm.toString(initializeCall()),
                "\""
            )
        );
    }
}
