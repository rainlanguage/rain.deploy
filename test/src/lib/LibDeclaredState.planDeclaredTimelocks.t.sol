// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../src/lib/LibEdge.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {
    TwoStepOwnerDeclaration,
    TwoStepOwnerResourceKind
} from "../../../src/concrete/kind/TwoStepOwnerResourceKind.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockOwnable2StepBeacon} from "../../concrete/MockOwnable2StepBeacon.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

/// Targets owned by a real `TimelockController` the root Safe proposes on.
contract LibDeclaredStatePlanDeclaredTimelocksTest is Test {
    uint256 internal constant DELAY = 2 days;
    uint256 internal constant DECLARED_DELAY = 3 days;

    address internal rootSafe;
    address internal next;
    address internal declaredImplementation;
    OwnerResourceKind internal ownerKind;
    TwoStepOwnerResourceKind internal twoStepOwnerKind;
    BeaconImplementationResourceKind internal beaconKind;
    TimelockResourceKind internal timelockKind;
    MockPlannedCallsResourceKind internal mockKind;
    TimelockController internal timelock;
    TimelockController internal otherTimelock;
    MockOwnable internal owned;
    MockOwnable internal otherOwned;
    MockOwnable2StepBeacon internal twoStepOwned;
    UpgradeableBeacon internal beacon;
    Vm internal source;

    function setUp() public {
        rootSafe = makeAddr("rootSafe");
        next = makeAddr("next");
        ownerKind = new OwnerResourceKind();
        twoStepOwnerKind = new TwoStepOwnerResourceKind();
        beaconKind = new BeaconImplementationResourceKind();
        timelockKind = new TimelockResourceKind();
        mockKind = new MockPlannedCallsResourceKind();
        timelock = new TimelockController(DELAY, one(rootSafe), one(address(0)), address(0));
        otherTimelock = new TimelockController(DELAY, one(rootSafe), one(address(0)), address(0));
        address current = address(new MockImplementation());
        declaredImplementation = address(new MockImplementation());
        owned = new MockOwnable(address(timelock));
        otherOwned = new MockOwnable(address(otherTimelock));
        twoStepOwned = new MockOwnable2StepBeacon(current, address(timelock));
        beacon = new UpgradeableBeacon(current, address(timelock));
        source = LibSubgraphSnapshotFile.write(
            "plan-declared-timelocks",
            block.number,
            string.concat(
                LibSubgraphSnapshotFile.indexedTarget(address(timelock)),
                ",",
                LibSubgraphSnapshotFile.indexedTarget(address(otherTimelock))
            ),
            "",
            ""
        );
    }

    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(source, state, LibDeclaredState.expectedStateHash(state));
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function resources(Resource memory a) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](1);
        list[0] = a;
        return list;
    }

    function resources(Resource memory a, Resource memory b) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function resources(Resource memory a, Resource memory b, Resource memory c)
        internal
        pure
        returns (Resource[] memory)
    {
        Resource[] memory list = new Resource[](3);
        list[0] = a;
        list[1] = b;
        list[2] = c;
        return list;
    }

    function declaredState(Resource[] memory declared) internal view returns (DeclaredState memory) {
        Resource[] memory list = new Resource[](declared.length + 1);
        for (uint256 i = 0; i < declared.length; i++) {
            list[i] = declared[i];
        }
        list[declared.length] = mockKind.declaringSafe("root safe", rootSafe);
        return
            DeclaredState({
                chainId: block.chainid, rootSafe: rootSafe, resources: list, dataSources: new DataSource[](0)
            });
    }

    function planned(Resource[] memory declared) internal view returns (PlannedCall[] memory) {
        return this.externalPlan(declaredState(declared)).calls;
    }

    function timelockDeclaration(TimelockController controller) internal view returns (TimelockDeclaration memory) {
        return TimelockDeclaration({
            timelock: address(controller),
            codehash: address(controller).codehash,
            minDelay: DELAY,
            proposers: one(rootSafe),
            executors: one(address(0)),
            cancellers: one(rootSafe)
        });
    }

    /// Declares `controller` in the state it is deployed in.
    function timelockResource(TimelockController controller) internal view returns (Resource memory) {
        return timelockKind.resource("governance", timelockDeclaration(controller));
    }

    function ownerResource(MockOwnable target) internal view returns (Resource memory) {
        return ownerKind.resource("owned", OwnerDeclaration({target: address(target), owner: next}));
    }

    function twoStepOwnerResource() internal view returns (Resource memory) {
        return
            twoStepOwnerKind.resource("two-step", TwoStepOwnerDeclaration({target: address(twoStepOwned), owner: next}));
    }

    function beaconResource() internal view returns (Resource memory) {
        return beaconKind.resource(
            "beacon",
            BeaconImplementationDeclaration({
                beacon: address(beacon),
                beaconCodehash: address(beacon).codehash,
                implementation: declaredImplementation
            })
        );
    }

    function handover() internal view returns (bytes memory) {
        return abi.encodeCall(Ownable.transferOwnership, (next));
    }

    function upgrade() internal view returns (bytes memory) {
        return abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation));
    }

    function mockCall(address controller, address target, bytes memory data)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: controller,
            target: target,
            data: data,
            description: "mock",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
    }

    function mockResource(PlannedCall memory call) internal view returns (Resource memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call;
        return mockKind.resource("mock", "", calls);
    }

    function assertRefused(Resource[] memory declared, address controller, address target) internal {
        DeclaredState memory state = declaredState(declared);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.TimelockNotDeclared.selector, controller, target));
        this.externalPlan(state);
    }

    function assertCall(PlannedCall memory call, address controller, address target, bytes memory data) internal pure {
        assertEq(call.timelock, controller);
        assertEq(call.target, target);
        assertEq(call.data, data);
    }

    function assertOnlyCall(Resource[] memory declared, address target, bytes memory data) internal view {
        PlannedCall[] memory calls = planned(declared);
        assertEq(calls.length, 1);
        assertCall(calls[0], address(timelock), target, data);
    }

    function testOwnerBehindUndeclaredTimelockRevertsTimelockNotDeclared() external {
        assertRefused(resources(ownerResource(owned)), address(timelock), address(owned));
    }

    function testTwoStepOwnerBehindUndeclaredTimelockRevertsTimelockNotDeclared() external {
        assertRefused(resources(twoStepOwnerResource()), address(timelock), address(twoStepOwned));
    }

    function testBeaconBehindUndeclaredTimelockRevertsTimelockNotDeclared() external {
        assertRefused(resources(beaconResource()), address(timelock), address(beacon));
    }

    function assertPlannedBehindTheDeclaredTimelock(Resource memory dependent, address target, bytes memory data)
        internal
        view
    {
        assertOnlyCall(resources(timelockResource(timelock), dependent), target, data);
        assertOnlyCall(resources(dependent, timelockResource(timelock)), target, data);
    }

    function testOwnerBehindDeclaredTimelockIsPlannedOnItWhicheverIsDeclaredFirst() external view {
        assertPlannedBehindTheDeclaredTimelock(ownerResource(owned), address(owned), handover());
    }

    function testTwoStepOwnerBehindDeclaredTimelockIsPlannedOnItWhicheverIsDeclaredFirst() external view {
        assertPlannedBehindTheDeclaredTimelock(twoStepOwnerResource(), address(twoStepOwned), handover());
    }

    function testBeaconBehindDeclaredTimelockIsPlannedOnItWhicheverIsDeclaredFirst() external view {
        assertPlannedBehindTheDeclaredTimelock(beaconResource(), address(beacon), upgrade());
    }

    function assertAnotherTimelockDoesNotSatisfy(Resource memory dependent, address target) internal {
        assertRefused(resources(timelockResource(otherTimelock), dependent), address(timelock), target);
        assertRefused(resources(dependent, timelockResource(otherTimelock)), address(timelock), target);
    }

    function testTimelockResourceForAnotherTimelockDoesNotSatisfy() external {
        assertAnotherTimelockDoesNotSatisfy(ownerResource(owned), address(owned));
        assertAnotherTimelockDoesNotSatisfy(twoStepOwnerResource(), address(twoStepOwned));
        assertAnotherTimelockDoesNotSatisfy(beaconResource(), address(beacon));
    }

    function testTwoUndeclaredTimelocksRevertNamingTheFirstInResourceOrder() external {
        assertRefused(resources(ownerResource(owned), ownerResource(otherOwned)), address(timelock), address(owned));
        assertRefused(
            resources(ownerResource(otherOwned), ownerResource(owned)), address(otherTimelock), address(otherOwned)
        );
    }

    function testDeclaredTimelockLeavesACallBehindAnotherRefused() external {
        assertRefused(
            resources(timelockResource(timelock), ownerResource(owned), ownerResource(otherOwned)),
            address(otherTimelock),
            address(otherOwned)
        );
    }

    function testEveryTimelockDeclaredPlansEachCallBehindItsOwn() external view {
        Resource[] memory declared = new Resource[](4);
        declared[0] = ownerResource(owned);
        declared[1] = timelockResource(otherTimelock);
        declared[2] = ownerResource(otherOwned);
        declared[3] = timelockResource(timelock);
        PlannedCall[] memory calls = planned(declared);
        assertEq(calls.length, 2);
        assertCall(calls[0], address(timelock), address(owned), handover());
        assertCall(calls[1], address(otherTimelock), address(otherOwned), handover());
    }

    function testTwoUndeclaredCallsOfOneResourceRevertNamingTheFirstInCallOrder(
        address first,
        address firstTarget,
        address second,
        address secondTarget
    ) external {
        vm.assume(first != address(0) && second != address(0));
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = mockCall(first, firstTarget, "first");
        calls[1] = mockCall(second, secondTarget, "second");
        assertRefused(resources(mockKind.resource("mock", "", calls)), first, firstTarget);
    }

    function testUndeclaredCallIsNamedInResourceOrderNotExecutionOrder() external {
        bytes32 edge = LibEdge.initialised(address(owned));
        PlannedCall memory runsSecond = mockCall(address(timelock), address(owned), "second");
        runsSecond.uses = LibEdge.one(edge);
        PlannedCall memory runsFirst = mockCall(address(otherTimelock), address(otherOwned), "first");
        runsFirst.creates = LibEdge.one(edge);
        Resource[] memory declared = new Resource[](4);
        declared[0] = mockResource(runsSecond);
        declared[1] = mockResource(runsFirst);
        declared[2] = timelockResource(timelock);
        declared[3] = timelockResource(otherTimelock);
        PlannedCall[] memory calls = planned(declared);
        assertEq(calls.length, 2);
        assertCall(calls[0], address(otherTimelock), address(otherOwned), "first");
        assertCall(calls[1], address(timelock), address(owned), "second");

        assertRefused(resources(declared[0], declared[1]), address(timelock), address(owned));
    }

    function testCallBehindAnyUndeclaredTimelockRevertsTimelockNotDeclared(
        address controller,
        address declaredController,
        address target
    ) external {
        vm.assume(controller != address(0) && controller != declaredController);
        Resource memory gated = mockResource(mockCall(controller, target, "gated"));
        Resource memory declaring = mockKind.declaring("declaring", declaredController);
        assertRefused(resources(gated), controller, target);
        assertRefused(resources(gated, declaring), controller, target);
        assertRefused(resources(declaring, gated), controller, target);
    }

    function testCallBehindAnyDeclaredTimelockIsPlanned(address controller, address target, bytes memory data)
        external
        view
    {
        vm.assume(controller != address(0));
        Resource memory gated = mockResource(mockCall(controller, target, data));
        Resource memory declaring = mockKind.declaring("declaring", controller);
        PlannedCall[] memory before = planned(resources(declaring, gated));
        assertEq(before.length, 1);
        assertCall(before[0], controller, target, data);
        PlannedCall[] memory afterwards = planned(resources(gated, declaring));
        assertEq(afterwards.length, 1);
        assertCall(afterwards[0], controller, target, data);
    }

    function testCallBehindNoTimelockNeedsNoTimelockDeclared(address target, bytes memory data) external view {
        PlannedCall[] memory calls = planned(resources(mockResource(mockCall(address(0), target, data))));
        assertEq(calls.length, 1);
        assertCall(calls[0], address(0), target, data);
    }

    function testTimelockKindSelfCallsNeedNoOtherTimelockDeclared() external {
        address proposer = makeAddr("proposer");
        TimelockDeclaration memory declaration = timelockDeclaration(timelock);
        declaration.minDelay = DECLARED_DELAY;
        declaration.proposers = new address[](2);
        declaration.proposers[0] = rootSafe;
        declaration.proposers[1] = proposer;

        PlannedCall[] memory calls = planned(resources(timelockKind.resource("governance", declaration)));

        assertEq(calls.length, 2);
        assertCall(
            calls[0],
            address(timelock),
            address(timelock),
            abi.encodeCall(IAccessControl.grantRole, (timelock.PROPOSER_ROLE(), proposer))
        );
        assertCall(
            calls[1],
            address(timelock),
            address(timelock),
            abi.encodeCall(TimelockController.updateDelay, (DECLARED_DELAY))
        );
    }
}
