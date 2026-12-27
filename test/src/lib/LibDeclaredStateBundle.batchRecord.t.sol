// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";

contract LibDeclaredStateBundleBatchRecordTest is Test {
    address internal constant CHECKER = address(0xC0FFEE);
    address internal constant ROOT = LibRegistryAuthority.ROOT_AUTHORITY;
    address internal constant REGISTRY = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;
    uint256 internal constant DELAY = 1 days;

    IMigrationRegistryV5 internal sRegistry;
    address internal sSafe;
    TimelockController internal sTimelock;

    function setUp() public {
        sRegistry = IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
        sSafe = makeAddr("safe");
        address[] memory proposers = new address[](1);
        proposers[0] = sSafe;
        sTimelock = new TimelockController(DELAY, proposers, new address[](1), address(0));
    }

    function plannedCall(address timelock, address target, bytes memory data)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: timelock,
            target: target,
            data: data,
            description: "call",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
    }

    function gatedPlan(address timelock) internal pure returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = plannedCall(timelock, address(0xA1), hex"aa01");
        return DeclaredStatePlan({
            calls: calls,
            checks: new PreStateCheck[](0),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
    }

    function mixedPlan(address timelock) internal pure returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = plannedCall(address(0), address(0xD1), hex"dd01");
        calls[1] = plannedCall(timelock, address(0xA1), hex"aa01");
        return DeclaredStatePlan({
            calls: calls,
            checks: new PreStateCheck[](0),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
    }

    function externalTimelockBatch(address timelock, bytes32 namespace, bytes32 stateHash)
        external
        view
        returns (TimelockBatch memory)
    {
        return LibDeclaredStateBundle.timelockBatch(timelock, CHECKER, gatedPlan(timelock), namespace, stateHash);
    }

    function externalBuild(
        address rootSafe,
        bytes32 namespace,
        bytes32 stateHash,
        uint256 pinnedBlock,
        TimelockBatch memory batch
    ) external view returns (DeclaredStateBundle memory) {
        return LibDeclaredStateBundle.build(
            mixedPlan(batch.timelock), CHECKER, rootSafe, namespace, stateHash, pinnedBlock, batch
        );
    }

    function approve(bytes32 namespace, address delegate) internal {
        vm.prank(ROOT);
        sRegistry.approveV5(namespace, delegate);
    }

    function onto(bytes32 namespace, bytes32 head) internal pure returns (Prerequisite[] memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: ROOT, namespace: namespace, migration: head});
        return prerequisites;
    }

    function recordData(bytes32 namespace, bytes32 stateHash, bytes32 head) internal pure returns (bytes memory) {
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (ROOT, namespace, keccak256(abi.encode(stateHash, head)), onto(namespace, head), "")
        );
    }

    function land(bytes32 namespace, bytes32 migration) internal {
        address other = makeAddr("other delegate");
        approve(namespace, other);
        vm.prank(other);
        sRegistry.applyMigrationV5(ROOT, namespace, migration, onto(namespace, MIGRATION_HEAD_GENESIS), "");
    }

    function sendBundle(DeclaredStateBundle memory bundle) internal {
        for (uint256 i = 0; i < bundle.txs.length; i++) {
            vm.prank(sSafe);
            (bool success, bytes memory reason) = bundle.txs[i].to.call(bundle.txs[i].data);
            assertEq(reason, "");
            assertTrue(success);
        }
    }

    function refusal(address delegate, bytes32 namespace) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredStateBundle.RootLineWriterNotApproved.selector, delegate, namespace);
    }

    function testScheduledBatchEndsWithExactlyTheRecordAndTheSafeBundleHoldsNoRegistryCall(
        bytes32 namespace,
        bytes32 stateHash,
        uint256 pinnedBlock
    ) external {
        vm.assume(namespace != bytes32(0));
        approve(namespace, address(sTimelock));
        TimelockBatch memory batch = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
        DeclaredStateBundle memory bundle = this.externalBuild(sSafe, namespace, stateHash, pinnedBlock, batch);

        assertEq(batch.targets.length, 3);
        assertEq(batch.targets[2], REGISTRY);
        assertEq(batch.values[2], 0);
        assertEq(batch.payloads[2], recordData(namespace, stateHash, MIGRATION_HEAD_GENESIS));
        assertEq(batch.descriptions[2], "migration registry record");
        assertEq(bundle.migration, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
        assertEq(bundle.txs.length, 3);
        for (uint256 i = 0; i < bundle.txs.length; i++) {
            assertNotEq(bundle.txs[i].to, REGISTRY);
        }
        assertEq(bundle.txs[2].to, address(sTimelock));
        assertEq(
            bundle.txs[2].data,
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (
                    batch.targets,
                    batch.values,
                    batch.payloads,
                    bytes32(0),
                    keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)),
                    DELAY
                )
            )
        );
    }

    function testScheduleLeavesTheLineHeadAndTheExecutedBatchMovesItAsTheTimelock(bytes32 namespace, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        approve(namespace, address(sTimelock));
        TimelockBatch memory batch = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
        bytes32 migration = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));

        sendBundle(this.externalBuild(sSafe, namespace, stateHash, block.number, batch));
        assertTrue(sTimelock.isOperationPending(batch.id));
        assertEq(sRegistry.headV5(ROOT, namespace), MIGRATION_HEAD_GENESIS);
        assertEq(sRegistry.appliedV5(ROOT, namespace, migration), 0);

        vm.warp(sTimelock.getTimestamp(batch.id));
        vm.prank(makeAddr("anyone"));
        sTimelock.executeBatch(batch.targets, batch.values, batch.payloads, bytes32(0), migration);
        assertTrue(sTimelock.isOperationDone(batch.id));
        assertEq(sRegistry.headV5(ROOT, namespace), migration);
        assertEq(sRegistry.appliedV5(ROOT, namespace, migration), block.timestamp);
        assertEq(sRegistry.appliedOntoV5(ROOT, namespace, migration), MIGRATION_HEAD_GENESIS);
        assertEq(sRegistry.appliedByV5(ROOT, namespace, migration), address(sTimelock));
        assertEq(sRegistry.headV5(address(sTimelock), namespace), MIGRATION_HEAD_GENESIS);
        assertEq(sRegistry.headV5(sSafe, namespace), MIGRATION_HEAD_GENESIS);
    }

    function testBatchForATimelockNotApprovedOnTheRootLineIsRefused(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        vm.expectRevert(refusal(address(sTimelock), namespace));
        this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
    }

    function testSafesApprovalAloneDoesNotLetItsTimelockRecord(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        approve(namespace, sSafe);
        vm.expectRevert(refusal(address(sTimelock), namespace));
        this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
    }

    function testTimelockApprovedInAnotherNamespaceIsRefused(bytes32 namespace, bytes32 other, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        vm.assume(other != bytes32(0) && other != namespace);
        approve(other, address(sTimelock));
        vm.expectRevert(refusal(address(sTimelock), namespace));
        this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
    }

    function testTimelockedBuildFromAnUnapprovedSafeIsNotRefused(address rootSafe, bytes32 namespace, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        vm.assume(rootSafe != address(0) && rootSafe != ROOT && rootSafe != address(sTimelock));
        approve(namespace, address(sTimelock));
        assertFalse(sRegistry.approvedV5(ROOT, namespace, rootSafe));
        TimelockBatch memory batch = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);

        DeclaredStateBundle memory bundle = this.externalBuild(rootSafe, namespace, stateHash, block.number, batch);

        assertEq(bundle.txs.length, 3);
        assertEq(bundle.txs[2].to, address(sTimelock));
        assertEq(bundle.migration, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
    }

    function testBatchIdHoldsAcrossBlocksAndTimeAndChangesWhenTheLineHeadMoves(
        bytes32 namespace,
        bytes32 stateHash,
        uint256 blockNumber,
        uint64 timestamp,
        bytes32 landed
    ) external {
        vm.assume(namespace != bytes32(0));
        vm.assume(landed != bytes32(0) && landed != MIGRATION_HEAD_GENESIS);
        vm.assume(timestamp != 0);
        approve(namespace, address(sTimelock));
        TimelockBatch memory first = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);

        vm.roll(blockNumber);
        vm.warp(timestamp);
        TimelockBatch memory later = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
        assertEq(later.id, first.id);
        assertEq(later.payloads[2], first.payloads[2]);

        land(namespace, landed);
        TimelockBatch memory moved = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
        assertNotEq(moved.id, first.id);
        assertEq(moved.payloads[2], recordData(namespace, stateHash, landed));
        assertEq(
            moved.id,
            sTimelock.hashOperationBatch(
                moved.targets, moved.values, moved.payloads, bytes32(0), keccak256(abi.encode(stateHash, landed))
            )
        );
    }

    function testScheduledBatchRevertsAtExecutionOnceAnotherRecordMovedTheLineHead(
        bytes32 namespace,
        bytes32 stateHash,
        bytes32 landed
    ) external {
        vm.assume(namespace != bytes32(0));
        vm.assume(landed != bytes32(0) && landed != MIGRATION_HEAD_GENESIS);
        approve(namespace, address(sTimelock));
        TimelockBatch memory batch = this.externalTimelockBatch(address(sTimelock), namespace, stateHash);
        sendBundle(this.externalBuild(sSafe, namespace, stateHash, block.number, batch));
        land(namespace, landed);
        vm.warp(sTimelock.getTimestamp(batch.id));

        vm.expectRevert(
            abi.encodeWithSelector(
                IMigrationRegistryV5.UnexpectedMigrationHead.selector,
                ROOT,
                namespace,
                ROOT,
                namespace,
                MIGRATION_HEAD_GENESIS,
                landed
            )
        );
        sTimelock.executeBatch(
            batch.targets,
            batch.values,
            batch.payloads,
            bytes32(0),
            keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS))
        );
        assertTrue(sTimelock.isOperationReady(batch.id));
        assertEq(sRegistry.headV5(ROOT, namespace), landed);
    }
}
