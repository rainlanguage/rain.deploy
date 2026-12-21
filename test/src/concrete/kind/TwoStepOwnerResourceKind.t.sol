// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin-contracts-5.7.0/access/Ownable2Step.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SafetyRule
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibSafetyRuleBuild} from "../../../lib/LibSafetyRuleBuild.sol";
import {MockSafe} from "../../../concrete/MockSafe.sol";
import {
    TwoStepOwnerDeclaration,
    TwoStepOwnerResourceKind
} from "../../../../src/concrete/kind/TwoStepOwnerResourceKind.sol";
import {MockOwnable2StepBeacon} from "../../../concrete/MockOwnable2StepBeacon.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract TwoStepOwnerResourceKindTest is Test {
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
        return kind.plan(rootSafe, "beacon", declaration, LibDeclaredState.observe(vm, kind.observe(declaration)));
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
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(0), DECLARED)), "zero target");
    }

    function testCheckRefusesZeroOwner() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), address(0))), "zero owner");
    }

    function testCheckRefusesZeroTargetBeforeZeroOwner() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(0), address(0))), "zero target");
    }

    function testCheckAcceptsNonZeroTargetAndOwner() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), DECLARED)), "");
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

    function testPlanOwnerOutOfReachReverts() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        bytes memory declaration = data(address(target), DECLARED);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(TwoStepOwnerResourceKind.OwnerOutOfReach.selector, address(target), OTHER)
        );
        kind.plan(ROOT, "beacon", declaration, results);
    }

    function testPlanOwnerOutOfReachWhenPendingIsNotDeclared() external {
        vm.prank(ROOT);
        target.transferOwnership(OTHER);
        vm.prank(OTHER);
        target.acceptOwnership();
        vm.prank(OTHER);
        target.transferOwnership(ROOT);
        bytes memory declaration = data(address(target), DECLARED);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(TwoStepOwnerResourceKind.OwnerOutOfReach.selector, address(target), OTHER)
        );
        kind.plan(ROOT, "beacon", declaration, results);
    }

    function testPlanRevertingOwnerReadRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declaration = data(address(reverting), DECLARED);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(Ownable.owner, ()),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT, "beacon", declaration, results);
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
        kind.plan(ROOT, "beacon", data(address(target), DECLARED), results);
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

    function safeAuthority() internal returns (address) {
        return address(new MockSafe(MockSafe.Mode.Gate, new address[](0), 1, ""));
    }

    function testCheckRefusesDeployKeyAsOwnerUnderNoDeployKey() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(DECLARED)),
                new Resource[](0),
                data(address(target), DECLARED)
            ),
            "deploy key holds authority"
        );
    }

    function testCheckAcceptsOtherOwnerUnderNoDeployKey() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(address(0xDE))),
                new Resource[](0),
                data(address(target), DECLARED)
            ),
            ""
        );
    }

    function testCheckRefusesCodelessOwnerUnderAuthorityIsSafe() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe()),
                new Resource[](0),
                data(address(target), DECLARED)
            ),
            "authority is not a Safe"
        );
    }

    function testCheckRefusesNonSafeContractOwnerUnderAuthorityIsSafe() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe()),
                new Resource[](0),
                data(address(target), address(target))
            ),
            "authority is not a Safe"
        );
    }

    function testCheckAcceptsSafeOwnerUnderAuthorityIsSafe() external {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe()),
                new Resource[](0),
                data(address(target), safeAuthority())
            ),
            ""
        );
    }

    function testCheckIgnoresRulesThatDoNotApplyToOwners() external view {
        SafetyRule[] memory rules = new SafetyRule[](3);
        rules[0] = LibSafetyRuleBuild.minSafeThreshold(type(uint256).max);
        rules[1] = LibSafetyRuleBuild.minTimelockDelay(type(uint256).max);
        rules[2] = LibSafetyRuleBuild.timelockExecutorOpen();
        assertEq(kind.check(rules, new Resource[](0), data(address(target), DECLARED)), "");
    }

    function testCheckRefusesZeroOwnerBeforeRules() external view {
        assertEq(
            kind.check(LibSafetyRuleBuild.everyKind(address(0)), new Resource[](0), data(address(target), address(0))),
            "zero owner"
        );
    }
}
