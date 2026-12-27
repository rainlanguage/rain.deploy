// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin-contracts-5.7.0/access/Ownable2Step.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibRootSafeReach} from "../../../../src/lib/LibRootSafeReach.sol";
import {
    TwoStepOwnerDeclaration,
    TwoStepOwnerResourceKind
} from "../../../../src/concrete/kind/TwoStepOwnerResourceKind.sol";
import {MockOwnable2StepBeacon} from "../../../concrete/MockOwnable2StepBeacon.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract TwoStepOwnerResourceKindTest is Test {
    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant ROOT = address(0xA0);
    address internal constant OTHER = address(0xB0);
    address internal constant DECLARED = address(0xD0);

    TwoStepOwnerResourceKind internal kind;
    MockOwnable2StepBeacon internal target;

    function setUp() public {
        kind = new TwoStepOwnerResourceKind();
        target = new MockOwnable2StepBeacon(address(new MockImplementation()), ROOT);
    }

    function data(address targetAddress, address owner) internal pure returns (bytes memory) {
        return abi.encode(TwoStepOwnerDeclaration({target: targetAddress, owner: owner}));
    }

    function planObserved(address rootSafe, address owner) internal view returns (PlannedCall[] memory) {
        bytes memory declaration = data(address(target), owner);
        return kind.plan(
            rootSafe,
            STATE_HASH,
            "beacon",
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
    }

    function execute(address caller, PlannedCall memory call) internal {
        vm.prank(caller);
        (bool success,) = call.target.call(call.data);
        assertTrue(success);
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource =
            kind.resource("beacon", TwoStepOwnerDeclaration({target: address(target), owner: DECLARED}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "beacon");
        assertEq(resource.data, data(address(target), DECLARED));
    }

    function testNameIsTwoStepOwner() external view {
        assertEq(kind.name(), "two-step-owner");
    }

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory declared = kind.declares(anyData);
        assertEq(declared.safe, address(0));
        assertEq(declared.timelock, address(0));
    }

    function testObserveReadsOwnerThenPendingOwnerOnTarget() external view {
        Observation[] memory observations = kind.observe(data(address(target), DECLARED));
        assertEq(observations.length, 2);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].target, address(target));
        assertEq(observations[0].data, abi.encodeCall(Ownable.owner, ()));
        assertEq(observations[1].target, address(target));
        assertEq(observations[1].data, abi.encodeCall(Ownable2Step.pendingOwner, ()));
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0), DECLARED)), "zero target");
    }

    function testCheckRefusesZeroOwner() external view {
        assertEq(kind.check(data(address(target), address(0))), "zero owner");
    }

    function testCheckRefusesZeroTargetBeforeZeroOwner() external view {
        assertEq(kind.check(data(address(0), address(0))), "zero target");
    }

    function testCheckAcceptsNonZeroTargetAndOwner() external view {
        assertEq(kind.check(data(address(target), DECLARED)), "");
    }

    function testPlanDeclaredOwnerAlreadyOwnerPlansNoCalls() external view {
        assertEq(planObserved(ROOT, ROOT).length, 0);
    }

    function testPlanDeclaredOwnerAlreadyOwnerPlansNoCallsEvenWhenRootIsNotOwner() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        assertEq(planObserved(ROOT, OTHER).length, 0);
    }

    function testPlanRootOwnedTransfersToDeclared() external view {
        PlannedCall[] memory calls = planObserved(ROOT, DECLARED);
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(calls[0].description, "transfer ownership of beacon to 0x00000000000000000000000000000000000000d0");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT, address(target), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED, address(target), LibEdge.PENDING_OWNER)));
        assertEq(calls[0].destroys.length, 0);
    }

    function testPlanRootOwnedWithOtherPendingTransfersToDeclared() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        PlannedCall[] memory calls = planObserved(ROOT, DECLARED);
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
    }

    function testRePlanAfterTransferToNonRootOwnerIsEmpty() external {
        PlannedCall[] memory calls = planObserved(ROOT, DECLARED);
        execute(ROOT, calls[0]);
        assertEq(target.owner(), ROOT);
        assertEq(target.pendingOwner(), DECLARED);
        assertEq(planObserved(ROOT, DECLARED).length, 0);
    }

    function testPlanPendingToNonRootDeclaredPlansNoCalls() external {
        vm.prank(ROOT);
        target.transferOwnership(DECLARED);
        assertEq(planObserved(ROOT, DECLARED).length, 0);
    }

    function testPlanPendingToRootDeclaredAccepts() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        vm.prank(OTHER);
        target.transferOwnership(ROOT);

        PlannedCall[] memory calls = planObserved(ROOT, ROOT);
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(Ownable2Step.acceptOwnership, ()));
        assertEq(calls[0].description, "0x00000000000000000000000000000000000000a0 accepts ownership of beacon");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT, address(target), LibEdge.PENDING_OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(ROOT, address(target), LibEdge.OWNER)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.controls(ROOT, address(target), LibEdge.PENDING_OWNER)));

        execute(ROOT, calls[0]);
        assertEq(target.owner(), ROOT);
        assertEq(planObserved(ROOT, ROOT).length, 0);
    }

    function proposedOnBy(address proposer) internal returns (TimelockController) {
        address[] memory proposers = new address[](1);
        proposers[0] = proposer;
        return new TimelockController(DELAY, proposers, new address[](0), address(0));
    }

    function testPlanTimelockOwnedTransfersThroughTheTimelock() external {
        address timelock = address(proposedOnBy(ROOT));
        MockOwnable2StepBeacon owned = new MockOwnable2StepBeacon(address(new MockImplementation()), timelock);
        bytes memory declaration = data(address(owned), DECLARED);
        PlannedCall[] memory calls = kind.plan(
            ROOT,
            STATE_HASH,
            "beacon",
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, timelock);
        assertEq(calls[0].target, address(owned));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(calls[0].description, "transfer ownership of beacon to 0x00000000000000000000000000000000000000d0");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(timelock, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED, address(owned), LibEdge.PENDING_OWNER)));
        assertEq(calls[0].destroys.length, 0);

        execute(timelock, calls[0]);
        assertEq(owned.owner(), timelock);
        assertEq(owned.pendingOwner(), DECLARED);
        assertEq(
            kind.plan(
                ROOT,
                STATE_HASH,
                "beacon",
                declaration,
                new bytes[](0),
                LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
            )
            .length,
            0
        );
    }

    function testPlanOwnerTimelockTheRootDoesNotProposeOnIsOutOfReach() external {
        address timelock = address(proposedOnBy(OTHER));
        MockOwnable2StepBeacon owned = new MockOwnable2StepBeacon(address(new MockImplementation()), timelock);
        bytes memory declaration = data(address(owned), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(owned), timelock));
        kind.plan(ROOT, STATE_HASH, "beacon", declaration, new bytes[](0), results);
    }

    function testPlanOwnerOutOfReachReverts() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        bytes memory declaration = data(address(target), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(target), OTHER));
        kind.plan(ROOT, STATE_HASH, "beacon", declaration, new bytes[](0), results);
    }

    function testPlanOwnerOutOfReachWhenPendingIsNotDeclared() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        vm.prank(OTHER);
        target.transferOwnership(ROOT);
        bytes memory declaration = data(address(target), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(target), OTHER));
        kind.plan(ROOT, STATE_HASH, "beacon", declaration, new bytes[](0), results);
    }

    function testPlanRevertingOwnerReadRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declaration = data(address(reverting), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(Ownable.owner, ()),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT, STATE_HASH, "beacon", declaration, new bytes[](0), results);
    }

    function testPlanRevertedPendingOwnerReadRaisesObservationReverted(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = new ObservationResult[](2);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: address(target),
            data: abi.encodeCall(Ownable.owner, ()),
            success: true,
            returnData: abi.encode(ROOT)
        });
        results[1] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT, STATE_HASH, "beacon", data(address(target), DECLARED), new bytes[](0), results);
    }

    function testDescribeIsTransferDescription() external view {
        assertEq(
            kind.describe("beacon", data(address(target), DECLARED)),
            "transfer ownership of beacon to 0x00000000000000000000000000000000000000d0"
        );
    }

    function testEmitJsonIsChecksummedTargetAndOwner() external view {
        assertEq(
            kind.emitJson(data(address(target), DECLARED)),
            string.concat("\"target\":\"", vm.toString(address(target)), "\",\"owner\":\"", vm.toString(DECLARED), "\"")
        );
    }
}
