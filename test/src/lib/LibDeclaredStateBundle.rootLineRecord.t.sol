// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {IRegistryDelegatesV3} from "../../../src/interface/IRegistryDelegatesV3.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistry} from "../../../src/lib/LibMigrationRegistry.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";

contract LibDeclaredStateBundleRootLineRecordTest is Test {
    IMigrationRegistryV5 internal sRegistry;
    address internal sSafe;

    function setUp() public {
        sRegistry = IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
        sSafe = makeAddr("safe");
    }

    function externalRecordTx(address rootSafe, bytes32 namespace, bytes32 stateHash)
        external
        view
        returns (SafeTx memory)
    {
        return LibDeclaredStateBundle.recordTx(rootSafe, namespace, stateHash);
    }

    function externalBuild(address rootSafe, bytes32 namespace, bytes32 stateHash, uint256 pinnedBlock)
        external
        view
        returns (DeclaredStateBundle memory)
    {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: address(0xA1),
            data: hex"aa01",
            description: "call",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        TimelockBatch memory noBatch;
        return LibDeclaredStateBundle.build(
            DeclaredStatePlan({
                calls: calls,
                checks: new PreStateCheck[](0),
                expectations: new PreStateCheck[](0),
                expectationDescriptions: new string[](0)
            }),
            address(0xC0FFEE),
            rootSafe,
            namespace,
            stateHash,
            pinnedBlock,
            noBatch
        );
    }

    function assumeRecordable(bytes32 namespace, bytes32 migration) internal pure {
        vm.assume(namespace != bytes32(0));
        vm.assume(migration != bytes32(0) && migration != MIGRATION_HEAD_GENESIS);
    }

    function migrationOnto(bytes32 stateHash, bytes32 head) internal pure returns (bytes32) {
        return keccak256(abi.encode(stateHash, head));
    }

    function approveScoped(bytes32 namespace, address delegate) internal {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, delegate);
    }

    function rootLineCall(bytes32 namespace, bytes32 migration, bytes32 head) internal pure returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: namespace, migration: head});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration, prerequisites, "")
        );
    }

    function assertRootLineRecord(SafeTx memory record, bytes32 namespace, bytes32 migration, bytes32 head)
        internal
        pure
    {
        assertEq(record.to, LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(record.value, 0);
        assertEq(uint8(record.operation), uint8(Enum.Operation.Call));
        assertEq(record.data, rootLineCall(namespace, migration, head));
    }

    function send(address sender, SafeTx memory txn) internal {
        vm.prank(sender);
        (bool success, bytes memory reason) = txn.to.call(txn.data);
        assertEq(reason, "");
        assertTrue(success);
    }

    function checkBuildsARecordTheRegistryAccepts(address rootSafe, bytes32 namespace, bytes32 stateHash) internal {
        bytes32 migration = migrationOnto(stateHash, MIGRATION_HEAD_GENESIS);
        SafeTx memory record = this.externalRecordTx(rootSafe, namespace, stateHash);
        assertRootLineRecord(record, namespace, migration, MIGRATION_HEAD_GENESIS);
        send(rootSafe, record);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), rootSafe);
    }

    function testRecordIsTheRootLineCallOntoTheHeadAtAuthoring(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        assertRootLineRecord(
            this.externalRecordTx(sSafe, namespace, stateHash),
            namespace,
            migrationOnto(stateHash, MIGRATION_HEAD_GENESIS),
            MIGRATION_HEAD_GENESIS
        );
    }

    function testBuildEndsWithTheRootLineRecordOfTheStateHashAndLineHead(
        bytes32 namespace,
        bytes32 stateHash,
        uint256 pinnedBlock
    ) external {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        DeclaredStateBundle memory bundle = this.externalBuild(sSafe, namespace, stateHash, pinnedBlock);
        assertEq(bundle.txs.length, 3);
        assertRootLineRecord(
            bundle.txs[2], namespace, migrationOnto(stateHash, MIGRATION_HEAD_GENESIS), MIGRATION_HEAD_GENESIS
        );
    }

    function testExecutedRecordMovesTheRootLineHeadAndLeavesTheSafesLineUntouched(bytes32 namespace, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        bytes32 migration = migrationOnto(stateHash, MIGRATION_HEAD_GENESIS);
        send(sSafe, this.externalRecordTx(sSafe, namespace, stateHash));
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.appliedV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), block.timestamp);
        assertEq(
            sRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), MIGRATION_HEAD_GENESIS
        );
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), sSafe);
        assertEq(sRegistry.headV5(sSafe, namespace), MIGRATION_HEAD_GENESIS);
        assertEq(sRegistry.appliedV5(sSafe, namespace, migration), 0);
    }

    function testUnapprovedSafeIsRefused(address rootSafe, bytes32 namespace, bytes32 stateHash) external {
        vm.assume(rootSafe != address(0) && rootSafe != LibRegistryAuthority.ROOT_AUTHORITY);
        vm.assume(namespace != bytes32(0));
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredStateBundle.RootLineWriterNotApproved.selector, rootSafe, namespace)
        );
        this.externalRecordTx(rootSafe, namespace, stateHash);
    }

    function testBuildFromAnUnapprovedSafeIsRefused(bytes32 namespace, bytes32 stateHash, uint256 pinnedBlock)
        external
    {
        vm.assume(namespace != bytes32(0));
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredStateBundle.RootLineWriterNotApproved.selector, sSafe, namespace)
        );
        this.externalBuild(sSafe, namespace, stateHash, pinnedBlock);
    }

    function testApprovalScopedToTheNamespaceBuildsARecordTheRegistryAccepts(bytes32 namespace, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        checkBuildsARecordTheRegistryAccepts(sSafe, namespace, stateHash);
    }

    function testUnscopedApprovalBuildsARecordTheRegistryAccepts(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveUnscopedV5(sSafe);
        checkBuildsARecordTheRegistryAccepts(sSafe, namespace, stateHash);
    }

    function testRootAuthorityAsTheSafeBuildsARecordTheRegistryAccepts(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        checkBuildsARecordTheRegistryAccepts(LibRegistryAuthority.ROOT_AUTHORITY, namespace, stateHash);
    }

    function testApprovalScopedToAnotherNamespaceIsRefused(bytes32 namespace, bytes32 other, bytes32 stateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        vm.assume(other != bytes32(0) && other != namespace);
        approveScoped(other, sSafe);
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredStateBundle.RootLineWriterNotApproved.selector, sSafe, namespace)
        );
        this.externalRecordTx(sSafe, namespace, stateHash);
    }

    function testSecondRecordChainsOntoTheFirst(bytes32 namespace, bytes32 firstStateHash, bytes32 secondStateHash)
        external
    {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        bytes32 first = migrationOnto(firstStateHash, MIGRATION_HEAD_GENESIS);
        send(sSafe, this.externalRecordTx(sSafe, namespace, firstStateHash));

        bytes32 second = migrationOnto(secondStateHash, first);
        SafeTx memory record = this.externalRecordTx(sSafe, namespace, secondStateHash);
        assertRootLineRecord(record, namespace, second, first);
        send(sSafe, record);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), second);
        assertEq(sRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, second), first);
    }

    function testRecordChainsOntoTheRecordAnotherDelegateWroteFirst(bytes32 namespace, bytes32 prior, bytes32 stateHash)
        external
    {
        assumeRecordable(namespace, prior);
        address other = makeAddr("other delegate");
        approveScoped(namespace, other);
        approveScoped(namespace, sSafe);
        send(
            other,
            SafeTx({
                to: address(sRegistry),
                value: 0,
                data: rootLineCall(namespace, prior, MIGRATION_HEAD_GENESIS),
                operation: Enum.Operation.Call
            })
        );

        bytes32 migration = migrationOnto(stateHash, prior);
        SafeTx memory record = this.externalRecordTx(sSafe, namespace, stateHash);
        assertRootLineRecord(record, namespace, migration, prior);
        send(sSafe, record);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), prior);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, prior), other);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), sSafe);
    }

    function testNamespacesOverOneSafeHaveIndependentHeads(bytes32 a, bytes32 b, bytes32 stateInA, bytes32 stateInB)
        external
    {
        vm.assume(a != bytes32(0) && b != bytes32(0));
        vm.assume(a != b);
        approveScoped(a, sSafe);
        approveScoped(b, sSafe);
        bytes32 inA = migrationOnto(stateInA, MIGRATION_HEAD_GENESIS);
        bytes32 inB = migrationOnto(stateInB, MIGRATION_HEAD_GENESIS);
        send(sSafe, this.externalRecordTx(sSafe, a, stateInA));
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, b), MIGRATION_HEAD_GENESIS);

        SafeTx memory record = this.externalRecordTx(sSafe, b, stateInB);
        assertRootLineRecord(record, b, inB, MIGRATION_HEAD_GENESIS);
        send(sSafe, record);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, a), inA);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, b), inB);
    }

    function testSafeOnlyRecordIsTheLastTxAndHoldsAcrossBlocksUntilARecordLands(
        bytes32 namespace,
        bytes32 stateHash,
        uint256 firstBlock,
        uint256 secondBlock
    ) external {
        vm.assume(namespace != bytes32(0));
        approveScoped(namespace, sSafe);
        bytes32 first = migrationOnto(stateHash, MIGRATION_HEAD_GENESIS);

        vm.roll(firstBlock);
        DeclaredStateBundle memory early = this.externalBuild(sSafe, namespace, stateHash, block.number);
        vm.roll(secondBlock);
        DeclaredStateBundle memory late = this.externalBuild(sSafe, namespace, stateHash, block.number);

        assertEq(early.txs.length, 3);
        assertNotEq(early.txs[0].to, address(sRegistry));
        assertNotEq(early.txs[1].to, address(sRegistry));
        assertRootLineRecord(early.txs[2], namespace, first, MIGRATION_HEAD_GENESIS);
        assertEq(early.pinnedBlock, firstBlock);
        assertEq(late.pinnedBlock, secondBlock);
        assertEq(early.migration, first);
        assertEq(late.migration, first);
        assertEq(late.txs[2].data, early.txs[2].data);

        send(sSafe, early.txs[2]);
        DeclaredStateBundle memory next = this.externalBuild(sSafe, namespace, stateHash, block.number);
        assertNotEq(next.migration, first);
        assertEq(next.migration, migrationOnto(stateHash, first));
        assertRootLineRecord(next.txs[2], namespace, migrationOnto(stateHash, first), first);
    }

    function testRegistryAddressHoldingOtherCodeIsRefusedByTheRegistryCodeHashCheck(
        bytes32 namespace,
        bytes32 stateHash
    ) external {
        // Answers every call with the word 1: an approval, and a head.
        bytes memory imposter = hex"600160005260206000f3";
        vm.etch(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS, imposter);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibMigrationRegistry.UnexpectedMigrationRegistryCodeHash.selector,
                LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_CODEHASH,
                keccak256(imposter)
            )
        );
        this.externalRecordTx(sSafe, namespace, stateHash);
    }

    function testZeroNamespaceIsRefusedByTheRegistry(bytes32 stateHash) external {
        vm.expectRevert(abi.encodeWithSelector(IMigrationRegistryV5.ZeroNamespace.selector));
        this.externalRecordTx(sSafe, bytes32(0), stateHash);
    }

    function testZeroSafeIsRefusedByTheRegistry(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        vm.expectRevert(abi.encodeWithSelector(IRegistryDelegatesV3.ZeroDelegate.selector));
        this.externalRecordTx(address(0), namespace, stateHash);
    }
}
