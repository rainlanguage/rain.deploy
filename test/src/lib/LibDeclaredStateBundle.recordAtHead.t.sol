// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistry} from "../../../src/lib/LibMigrationRegistry.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";

contract LibDeclaredStateBundleRecordAtHeadTest is Test {
    address internal constant ROOT = LibRegistryAuthority.ROOT_AUTHORITY;
    address internal constant REGISTRY = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;

    function deployRegistry() internal returns (IMigrationRegistryV5) {
        return IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
    }

    function externalRecordAtHead(bytes32 namespace, bytes32 stateHash) external view returns (bytes32) {
        return LibDeclaredStateBundle.recordAtHead(namespace, stateHash);
    }

    function assumeLandable(bytes32 namespace, bytes32 landed) internal pure {
        vm.assume(namespace != bytes32(0));
        vm.assume(landed != bytes32(0) && landed != MIGRATION_HEAD_GENESIS);
    }

    /// `writer` writes `migration` onto the genesis of its own line in `namespace`.
    function land(IMigrationRegistryV5 registry, address writer, bytes32 namespace, bytes32 migration) internal {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: writer, namespace: namespace, migration: MIGRATION_HEAD_GENESIS});
        vm.prank(writer);
        registry.applyMigrationV5(writer, namespace, migration, prerequisites, "");
    }

    function testRecordAtHeadOnAnUntouchedLineIsTheRecordOntoGenesis(bytes32 namespace, bytes32 stateHash) external {
        vm.assume(namespace != bytes32(0));
        deployRegistry();
        bytes32 record = this.externalRecordAtHead(namespace, stateHash);
        assertEq(record, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
        assertEq(record, LibDeclaredStateBundle.recordMigration(stateHash, MIGRATION_HEAD_GENESIS));
    }

    function testRecordAtHeadIsTheRecordOntoTheRecordThatLandedOnTheRootLine(
        bytes32 namespace,
        bytes32 stateHash,
        bytes32 landed
    ) external {
        assumeLandable(namespace, landed);
        IMigrationRegistryV5 registry = deployRegistry();
        bytes32 untouched = this.externalRecordAtHead(namespace, stateHash);

        land(registry, ROOT, namespace, landed);

        bytes32 record = this.externalRecordAtHead(namespace, stateHash);
        assertEq(record, keccak256(abi.encode(stateHash, landed)));
        assertEq(record, LibDeclaredStateBundle.recordMigration(stateHash, landed));
        assertNotEq(record, untouched);
    }

    function testRecordLandingInAnotherNamespaceLeavesRecordAtHeadUnchanged(
        bytes32 namespace,
        bytes32 other,
        bytes32 stateHash,
        bytes32 landed
    ) external {
        assumeLandable(other, landed);
        vm.assume(namespace != bytes32(0) && namespace != other);
        IMigrationRegistryV5 registry = deployRegistry();
        bytes32 untouched = this.externalRecordAtHead(namespace, stateHash);

        land(registry, ROOT, other, landed);

        assertEq(registry.headV5(ROOT, other), landed);
        assertEq(this.externalRecordAtHead(namespace, stateHash), untouched);
        assertEq(untouched, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
    }

    function testRecordLandingOnAnotherWritersLineInTheSameNamespaceLeavesRecordAtHeadUnchanged(
        address writer,
        bytes32 namespace,
        bytes32 stateHash,
        bytes32 landed
    ) external {
        assumeLandable(namespace, landed);
        vm.assume(writer != address(0) && writer != ROOT);
        IMigrationRegistryV5 registry = deployRegistry();
        bytes32 untouched = this.externalRecordAtHead(namespace, stateHash);

        land(registry, writer, namespace, landed);

        assertEq(registry.headV5(writer, namespace), landed);
        assertEq(this.externalRecordAtHead(namespace, stateHash), untouched);
        assertEq(untouched, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
    }

    function testRecordAtHeadRevertsWhereTheRegistryHasNoCode(bytes32 namespace, bytes32 stateHash) external {
        assertEq(REGISTRY.code.length, 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibMigrationRegistry.UnexpectedMigrationRegistryCodeHash.selector,
                LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_CODEHASH,
                REGISTRY.codehash
            )
        );
        this.externalRecordAtHead(namespace, stateHash);
    }
}
