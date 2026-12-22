// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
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
import {LibRootSafeReach} from "../../../../src/lib/LibRootSafeReach.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract BeaconImplementationResourceKindTest is Test {
    uint256 internal constant DELAY = 2 days;
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant BEACON_OWNER = address(0xB0);

    BeaconImplementationResourceKind internal kind;
    UpgradeableBeacon internal beacon;
    address internal current;
    address internal declared;

    function setUp() public {
        kind = new BeaconImplementationResourceKind();
        current = address(new MockImplementation());
        declared = address(new MockImplementation());
        beacon = new UpgradeableBeacon(current, ROOT_SAFE);
    }

    function data(address beaconAddress, address implementation) internal pure returns (bytes memory) {
        return abi.encode(BeaconImplementationDeclaration({beacon: beaconAddress, implementation: implementation}));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource(
            "vault-beacon", BeaconImplementationDeclaration({beacon: address(beacon), implementation: declared})
        );
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault-beacon");
        assertEq(resource.data, data(address(beacon), declared));
    }

    function testNameIsBeaconImplementation() external view {
        assertEq(kind.name(), "beacon-implementation");
    }

    function planObserved(string memory label, bytes memory declaration) internal view returns (PlannedCall[] memory) {
        return kind.plan(
            ROOT_SAFE,
            label,
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
    }

    function proposedOnBy(address proposer) internal returns (TimelockController) {
        address[] memory proposers = new address[](1);
        proposers[0] = proposer;
        return new TimelockController(DELAY, proposers, new address[](0), address(0));
    }

    function answered(bytes memory callData, bytes memory returnData) internal view returns (ObservationResult memory) {
        return ObservationResult({
            form: ObservationForm.StaticCall,
            target: address(beacon),
            data: callData,
            success: true,
            returnData: returnData
        });
    }

    function implementationThenFailedOwnerRead(address resultTarget, bytes memory resultData, bytes memory returnData)
        internal
        view
        returns (ObservationResult[] memory)
    {
        ObservationResult[] memory results = new ObservationResult[](2);
        results[0] = answered(abi.encodeCall(UpgradeableBeacon.implementation, ()), abi.encode(current));
        results[1] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        return results;
    }

    function testObserveReadsImplementationThenOwnerOnBeacon() external view {
        Observation[] memory observations = kind.observe(data(address(beacon), declared));
        assertEq(observations.length, 2);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].target, address(beacon));
        assertEq(observations[0].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[1].target, address(beacon));
        assertEq(observations[1].data, abi.encodeCall(Ownable.owner, ()));
    }

    function testPlanRevertingImplementationReadRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declaration = data(address(reverting), declared);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(UpgradeableBeacon.implementation, ()),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, "vault-beacon", declaration, new bytes[](0), results);
    }

    function testPlanRevertedImplementationReadCarriesThePassedResult(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = new ObservationResult[](2);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        results[1] = answered(abi.encodeCall(Ownable.owner, ()), abi.encode(ROOT_SAFE));
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, "vault-beacon", data(address(beacon), declared), new bytes[](0), results);
    }

    function testPlanRevertedOwnerReadRefusesWhenAnUpgradeIsPlanned(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = implementationThenFailedOwnerRead(resultTarget, resultData, returnData);
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, "vault-beacon", data(address(beacon), declared), results);
    }

    function testPlanRevertedOwnerReadPlansNoCallsWhenImplementationMatches(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external view {
        ObservationResult[] memory results = implementationThenFailedOwnerRead(resultTarget, resultData, returnData);
        assertEq(kind.plan(ROOT_SAFE, "vault-beacon", data(address(beacon), current), results).length, 0);
    }

    function testPlanRevertingOwnerOnBeaconRefusesOnlyWhenAnUpgradeIsPlanned() external {
        vm.mockCallRevert(address(beacon), abi.encodeCall(Ownable.owner, ()), hex"c0ffee");
        assertEq(planObserved("vault-beacon", data(address(beacon), current)).length, 0);

        bytes memory declaration = data(address(beacon), declared);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(beacon),
                abi.encodeCall(Ownable.owner, ()),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, "vault-beacon", declaration, results);
    }

    function testPlanMatchedImplementationPlansNoCalls() external view {
        assertEq(planObserved("vault-beacon", data(address(beacon), current)).length, 0);
    }

    function testPlanMatchedImplementationWithOwnerOutOfReachPlansNoCalls() external {
        UpgradeableBeacon strangers = new UpgradeableBeacon(current, BEACON_OWNER);
        assertEq(planObserved("vault-beacon", data(address(strangers), current)).length, 0);
    }

    function assertOneUpgrade(UpgradeableBeacon owned, address timelock, address holder) internal view {
        PlannedCall[] memory calls = planObserved("vault-beacon", data(address(owned), declared));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, timelock);
        assertEq(calls[0].target, address(owned));
        assertEq(calls[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declared)));
        assertEq(
            calls[0].description,
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(holder, address(owned), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.beaconImplementation(address(owned), declared)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.beaconImplementation(address(owned), current)));
    }

    function testPlanRootSafeOwnedPlansOneDirectUpgrade() external view {
        assertOneUpgrade(beacon, address(0), ROOT_SAFE);
    }

    function testPlanTimelockOwnedPlansOneUpgradeThroughTheTimelock() external {
        address timelock = address(proposedOnBy(ROOT_SAFE));
        assertOneUpgrade(new UpgradeableBeacon(current, timelock), timelock, timelock);
    }

    function assertOutOfReach(address holder) internal {
        UpgradeableBeacon owned = new UpgradeableBeacon(current, holder);
        bytes memory declaration = data(address(owned), declared);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(owned), holder));
        kind.plan(ROOT_SAFE, "vault-beacon", declaration, results);
    }

    function testPlanOwnerWithoutCodeIsOutOfReach() external {
        assertOutOfReach(BEACON_OWNER);
    }

    function testPlanOwnerTimelockTheRootSafeDoesNotProposeOnIsOutOfReach() external {
        assertOutOfReach(address(proposedOnBy(BEACON_OWNER)));
    }

    function assertPlannedUpgradeConverges(address holder) internal {
        UpgradeableBeacon owned = new UpgradeableBeacon(current, holder);
        PlannedCall[] memory calls = planObserved("vault-beacon", data(address(owned), declared));
        vm.prank(holder);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(owned.implementation(), declared);
        assertEq(planObserved("vault-beacon", data(address(owned), declared)).length, 0);
    }

    function testPlannedDirectUpgradeConvergesToNoCalls() external {
        assertPlannedUpgradeConverges(ROOT_SAFE);
    }

    function testPlannedTimelockUpgradeConvergesToNoCalls() external {
        assertPlannedUpgradeConverges(address(proposedOnBy(ROOT_SAFE)));
    }

    function testDescribeIsUpgradeDescription() external view {
        assertEq(
            kind.describe("vault-beacon", data(address(beacon), declared)),
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
    }

    function testCheckRefusesZeroBeacon() external view {
        assertEq(kind.check(data(address(0), declared)), "zero beacon");
    }

    function testCheckRefusesZeroImplementation() external view {
        assertEq(kind.check(data(address(beacon), address(0))), "zero implementation");
    }

    function testCheckRefusesZeroBeaconBeforeZeroImplementation() external view {
        assertEq(kind.check(data(address(0), address(0))), "zero beacon");
    }

    function testCheckAcceptsNonZeroBeaconAndImplementation() external view {
        assertEq(kind.check(data(address(beacon), declared)), "");
    }
}
