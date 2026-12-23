// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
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
import {OwnerDeclaration, OwnerResourceKind} from "../../../../src/concrete/kind/OwnerResourceKind.sol";
import {MockOwnable} from "../../../concrete/MockOwnable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract OwnerResourceKindTest is Test {
    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant CURRENT = address(0xC0);
    address internal constant DECLARED = address(0xD0);

    OwnerResourceKind internal kind;
    MockOwnable internal target;

    function setUp() public {
        kind = new OwnerResourceKind();
        target = new MockOwnable(CURRENT);
    }

    function data(address targetAddress, address owner) internal pure returns (bytes memory) {
        return abi.encode(OwnerDeclaration({target: targetAddress, owner: owner}));
    }

    function proposedOnBy(address proposer) internal returns (TimelockController) {
        address[] memory proposers = new address[](1);
        proposers[0] = proposer;
        return new TimelockController(DELAY, proposers, new address[](0), address(0));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("vault", OwnerDeclaration({target: address(target), owner: DECLARED}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault");
        assertEq(resource.data, data(address(target), DECLARED));
    }

    function testNameIsOwner() external view {
        assertEq(kind.name(), "owner");
    }

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory declared = kind.declares(anyData);
        assertEq(declared.safe, address(0));
        assertEq(declared.timelock, address(0));
    }

    function planObserved(string memory label, bytes memory declaration) internal view returns (PlannedCall[] memory) {
        return kind.plan(
            ROOT_SAFE,
            STATE_HASH,
            label,
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
    }

    function testObserveIsOneOwnerReadOnTarget() external view {
        Observation[] memory observations = kind.observe(data(address(target), DECLARED));
        assertEq(observations.length, 1);
        assertEq(observations[0].target, address(target));
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].data, abi.encodeCall(Ownable.owner, ()));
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
        kind.plan(ROOT_SAFE, STATE_HASH, "vault", declaration, new bytes[](0), results);
    }

    function testPlanObservationRevertedCarriesThePassedResult(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "vault", data(address(target), DECLARED), new bytes[](0), results);
    }

    function testPlanMatchedOwnerPlansNoCalls() external view {
        assertEq(planObserved("vault", data(address(target), CURRENT)).length, 0);
    }

    function testPlanRootSafeOwnedPlansOneDirectTransfer() external {
        MockOwnable owned = new MockOwnable(ROOT_SAFE);
        PlannedCall[] memory calls = planObserved("vault", data(address(owned), DECLARED));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(owned));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(calls[0].description, "transfer ownership of vault to 0x00000000000000000000000000000000000000d0");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(owned), LibEdge.OWNER)));
    }

    function testPlanTimelockOwnedPlansOneTransferThroughTheTimelock() external {
        address timelock = address(proposedOnBy(ROOT_SAFE));
        MockOwnable owned = new MockOwnable(timelock);
        PlannedCall[] memory calls = planObserved("vault", data(address(owned), DECLARED));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, timelock);
        assertEq(calls[0].target, address(owned));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(calls[0].description, "transfer ownership of vault to 0x00000000000000000000000000000000000000d0");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(timelock, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.controls(timelock, address(owned), LibEdge.OWNER)));
    }

    function testPlanOwnerWithoutCodeIsOutOfReach() external {
        bytes memory declaration = data(address(target), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(target), CURRENT));
        kind.plan(ROOT_SAFE, STATE_HASH, "vault", declaration, new bytes[](0), results);
    }

    function testPlanOwnerTimelockTheRootSafeDoesNotProposeOnIsOutOfReach() external {
        address timelock = address(proposedOnBy(CURRENT));
        MockOwnable owned = new MockOwnable(timelock);
        bytes memory declaration = data(address(owned), DECLARED);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(owned), timelock));
        kind.plan(ROOT_SAFE, STATE_HASH, "vault", declaration, new bytes[](0), results);
    }

    function assertPlannedTransferConverges(address holder) internal {
        MockOwnable owned = new MockOwnable(holder);
        PlannedCall[] memory calls = planObserved("vault", data(address(owned), DECLARED));
        vm.prank(holder);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(owned.owner(), DECLARED);
        assertEq(planObserved("vault", data(address(owned), DECLARED)).length, 0);
    }

    function testPlannedDirectTransferConvergesToNoCalls() external {
        assertPlannedTransferConverges(ROOT_SAFE);
    }

    function testPlannedTimelockTransferConvergesToNoCalls() external {
        assertPlannedTransferConverges(address(proposedOnBy(ROOT_SAFE)));
    }

    function testDescribeIsTransferDescription() external view {
        assertEq(
            kind.describe("vault", data(address(target), DECLARED)),
            "transfer ownership of vault to 0x00000000000000000000000000000000000000d0"
        );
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
}
