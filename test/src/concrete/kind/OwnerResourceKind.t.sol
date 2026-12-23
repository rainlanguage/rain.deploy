// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../../src/concrete/kind/OwnerResourceKind.sol";
import {MockOwnable} from "../../../concrete/MockOwnable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract OwnerResourceKindTest is Test {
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

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("vault", OwnerDeclaration({target: address(target), owner: DECLARED}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault");
        assertEq(resource.data, data(address(target), DECLARED));
    }

    function testNameIsOwner() external view {
        assertEq(kind.name(), "owner");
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

    function testPlanDriftedOwnerPlansOneTransfer() external view {
        PlannedCall[] memory calls = planObserved("vault", data(address(target), DECLARED));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(calls[0].description, "transfer ownership of vault to 0x00000000000000000000000000000000000000d0");
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(target), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED, address(target), LibEdge.OWNER)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(target), LibEdge.OWNER)));
    }

    function testPlannedTransferConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved("vault", data(address(target), DECLARED));
        vm.prank(CURRENT);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(target.owner(), DECLARED);
        assertEq(planObserved("vault", data(address(target), DECLARED)).length, 0);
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
