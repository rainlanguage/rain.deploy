// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// `DeclaredStateBundleScript`'s registry record against a real Safe v1.4.1 on
/// a Base fork. The root authority approves nothing in `setUp`.
contract DeclaredStateBundleScriptRootLineRecordTest is Test {
    Safe internal sSafe;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    MockPlannedCallsResourceKind internal sMockKind;
    ExampleDeclaredStateBundleScript internal sScript;
    string internal sBundlePath;
    string internal sRecordPath;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/PreStateChecker.sol/PreStateChecker.json"));
        }
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sScript = new ExampleDeclaredStateBundleScript(sSafe);
    }

    /// Tests share the filesystem and run in parallel; a distinct chain id
    /// gives each its own bundle and record paths.
    function useChain(uint256 chainId) internal {
        vm.chainId(chainId);
        string memory dir = sScript.BUNDLE_DIR();
        vm.createDir(dir, true);
        string memory base = string.concat(dir, "/", vm.toString(block.chainid), "-", sScript.ROUND());
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
    }

    function approve(bytes32 namespace, address delegate) internal {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, delegate);
    }

    function ownerResource(string memory name, MockOwnable owned, address owner)
        internal
        view
        returns (Resource memory)
    {
        return sOwnerKind.resource(name, OwnerDeclaration({target: address(owned), owner: owner}));
    }

    function one(Resource memory resource) internal pure returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = resource;
        return resources;
    }

    function declared(Resource[] memory resources) internal view returns (Resource[] memory) {
        Resource[] memory all = new Resource[](resources.length + 1);
        for (uint256 i = 0; i < resources.length; i++) {
            all[i] = resources[i];
        }
        all[resources.length] = sMockKind.declaringSafe("root safe", address(sSafe));
        return all;
    }

    function migrationOf(Resource[] memory resources, bytes32 head) internal view returns (bytes32) {
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid,
            rootSafe: address(sSafe),
            resources: declared(resources),
            dataSources: new DataSource[](0)
        });
        return keccak256(abi.encode(keccak256(bytes(LibDeclaredState.expectedStateJson(state))), head));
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

    function assertRecord(SafeTx[] memory txs, bytes32 namespace, bytes32 migration, bytes32 head) internal view {
        assertEq(txs.length, 3);
        assertEq(txs[2].to, address(sRegistry));
        assertEq(txs[2].data, rootLineCall(namespace, migration, head));
    }

    function testUnapprovedSafeIsRefusedAndWritesNothing() external {
        useChain(84601);
        bytes32 namespace = sScript.NAMESPACE();
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(declared(one(ownerResource("vault", owned, makeAddr("next")))));
        uint256 nonce = sSafe.nonce();
        bytes memory refusal = abi.encodeWithSelector(
            LibDeclaredStateBundle.RootLineWriterNotApproved.selector, address(sSafe), namespace
        );

        vm.expectRevert(refusal);
        sScript.bundle();
        vm.expectRevert(refusal);
        sScript.run();
        assertNoFiles();
        assertEq(owned.owner(), address(sSafe));
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), MIGRATION_HEAD_GENESIS);
    }

    function testEmptyPlanFromAnUnapprovedSafeAuthorsNoRecordAndIsNotRefused() external {
        useChain(84602);
        bytes32 namespace = sScript.NAMESPACE();
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(declared(one(ownerResource("vault", owned, address(sSafe)))));
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.bundle().length, 0);
        assertEq(sScript.run(), bytes32(0));
        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), MIGRATION_HEAD_GENESIS);
    }

    function testSecondBundleChainsOntoTheFirstBundlesRecord() external {
        useChain(84603);
        bytes32 namespace = sScript.NAMESPACE();
        approve(namespace, address(sSafe));
        address next = makeAddr("next");
        Resource[] memory both = new Resource[](2);
        both[0] = ownerResource("vault", new MockOwnable(address(sSafe)), next);
        both[1] = ownerResource("second vault", new MockOwnable(address(sSafe)), next);

        sScript.setResources(declared(one(both[0])));
        bytes32 first = migrationOf(one(both[0]), MIGRATION_HEAD_GENESIS);
        assertRecord(sScript.bundle(), namespace, first, MIGRATION_HEAD_GENESIS);
        sScript.run();
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), first);

        sScript.setResources(declared(both));
        bytes32 second = migrationOf(both, first);
        assertNotEq(second, first);
        assertRecord(sScript.bundle(), namespace, second, first);
        sScript.run();
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), second);
        assertEq(sRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, second), first);
        assertEq(sRegistry.headV5(address(sSafe), namespace), MIGRATION_HEAD_GENESIS);
    }

    function testRecordChainsOntoTheRecordAnotherDelegateWroteFirst() external {
        useChain(84604);
        bytes32 namespace = sScript.NAMESPACE();
        address other = makeAddr("other delegate");
        approve(namespace, other);
        approve(namespace, address(sSafe));
        bytes32 prior = keccak256("prior");
        bytes memory priorCall = rootLineCall(namespace, prior, MIGRATION_HEAD_GENESIS);
        vm.prank(other);
        (bool success,) = address(sRegistry).call(priorCall);
        assertTrue(success);
        Resource[] memory resources = one(ownerResource("vault", new MockOwnable(address(sSafe)), makeAddr("next")));
        sScript.setResources(declared(resources));
        bytes32 migration = migrationOf(resources, prior);

        assertRecord(sScript.bundle(), namespace, migration, prior);
        sScript.run();
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), prior);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, prior), other);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), address(sSafe));
    }

    function testBindingsOverOneSafeWithDifferentNamespacesHaveIndependentHeads() external {
        useChain(84605);
        ExampleTimelockBundleScript otherBinding = new ExampleTimelockBundleScript(sSafe);
        vm.createDir(otherBinding.BUNDLE_DIR(), true);
        otherBinding.setPathName("independent-heads");
        bytes32 namespace = sScript.NAMESPACE();
        bytes32 otherNamespace = otherBinding.NAMESPACE();
        assertNotEq(namespace, otherNamespace);
        approve(namespace, address(sSafe));
        approve(otherNamespace, address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = one(ownerResource("vault", new MockOwnable(address(sSafe)), next));
        Resource[] memory otherResources = one(ownerResource("other vault", new MockOwnable(address(sSafe)), next));
        sScript.setResources(declared(resources));
        otherBinding.setResources(declared(otherResources));

        bytes32 migration = migrationOf(resources, MIGRATION_HEAD_GENESIS);
        sScript.run();
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, otherNamespace), MIGRATION_HEAD_GENESIS);

        bytes32 otherMigration = migrationOf(otherResources, MIGRATION_HEAD_GENESIS);
        assertRecord(otherBinding.bundle(), otherNamespace, otherMigration, MIGRATION_HEAD_GENESIS);
        otherBinding.run();
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, otherNamespace), otherMigration);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
    }

    function testBindingInANamespaceTheSafeIsNotApprovedInIsRefused() external {
        vm.chainId(84606);
        ExampleTimelockBundleScript otherBinding = new ExampleTimelockBundleScript(sSafe);
        bytes32 otherNamespace = otherBinding.NAMESPACE();
        approve(sScript.NAMESPACE(), address(sSafe));
        otherBinding.setResources(
            declared(one(ownerResource("vault", new MockOwnable(address(sSafe)), makeAddr("next"))))
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.RootLineWriterNotApproved.selector, address(sSafe), otherNamespace
            )
        );
        otherBinding.bundle();
    }

    function accounts(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function safeTimelock() internal returns (TimelockController) {
        return new TimelockController(2 days, accounts(address(sSafe)), accounts(address(0)), address(0));
    }

    /// `timelock` declared with one more proposer: the plan is one timelocked grant.
    function timelockedGrant(TimelockController timelock, address proposer) internal returns (Resource[] memory) {
        address[] memory proposers = new address[](2);
        proposers[0] = address(sSafe);
        proposers[1] = proposer;
        return one(
            new TimelockResourceKind()
                .resource(
                    "governance",
                    TimelockDeclaration({
                    timelock: address(timelock),
                    codehash: address(timelock).codehash,
                    minDelay: timelock.getMinDelay(),
                    proposers: proposers,
                    executors: accounts(address(0)),
                    cancellers: accounts(address(sSafe))
                })
                )
        );
    }

    function timelockBinding(TimelockController timelock, string memory pathName)
        internal
        returns (ExampleTimelockBundleScript)
    {
        ExampleTimelockBundleScript binding = new ExampleTimelockBundleScript(sSafe);
        binding.setPathName(pathName);
        vm.createDir(binding.BUNDLE_DIR(), true);
        string memory base = string.concat(binding.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        string memory subgraph = string.concat(base, ".subgraph.json");
        vm.writeFile(
            subgraph,
            string.concat(
                "{\"block\":",
                vm.toString(block.number),
                ",\"indexed\":[\"",
                vm.toString(address(timelock)),
                "\"],\"sets\":{}}"
            )
        );
        binding.setSubgraph(subgraph);
        return binding;
    }

    function testTimelockedPlanIsRefusedUntilTheTimelockItselfIsApprovedAndWritesNothing() external {
        vm.chainId(84607);
        TimelockController timelock = safeTimelock();
        ExampleTimelockBundleScript script = timelockBinding(timelock, "timelock-unapproved");
        bytes32 namespace = script.NAMESPACE();
        address proposer = makeAddr("new proposer");
        script.setResources(declared(timelockedGrant(timelock, proposer)));
        uint256 nonce = sSafe.nonce();
        bytes memory refusal = abi.encodeWithSelector(
            LibDeclaredStateBundle.RootLineWriterNotApproved.selector, address(timelock), namespace
        );

        vm.expectRevert(refusal);
        script.bundle();
        approve(namespace, address(sSafe));
        vm.expectRevert(refusal);
        script.bundle();
        vm.expectRevert(refusal);
        script.run();
        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertFalse(timelock.hasRole(timelock.PROPOSER_ROLE(), proposer));
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), MIGRATION_HEAD_GENESIS);
    }

    function testTimelockedPlanFromAnUnapprovedSafeIsNotRefusedAndRecordsAsTheTimelock() external {
        vm.chainId(84608);
        TimelockController timelock = safeTimelock();
        ExampleTimelockBundleScript script = timelockBinding(timelock, "safe-unapproved");
        bytes32 namespace = script.NAMESPACE();
        address proposer = makeAddr("new proposer");
        Resource[] memory resources = timelockedGrant(timelock, proposer);
        script.setResources(declared(resources));
        approve(namespace, address(timelock));
        bytes32 migration = migrationOf(resources, MIGRATION_HEAD_GENESIS);

        SafeTx[] memory txs = script.bundle();
        assertEq(txs.length, 2);
        for (uint256 i = 0; i < txs.length; i++) {
            assertTrue(txs[i].to != address(sRegistry));
        }
        script.run();

        assertTrue(timelock.hasRole(timelock.PROPOSER_ROLE(), proposer));
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
        assertEq(sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration), address(timelock));
    }

    function testSafeOnlyRecordIsTheLastTxHoldsAcrossBlocksAndChangesOnceARecordLands() external {
        useChain(84609);
        bytes32 namespace = sScript.NAMESPACE();
        approve(namespace, address(sSafe));
        address next = makeAddr("next");
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = one(ownerResource("vault", owned, next));
        sScript.setResources(declared(resources));
        bytes32 first = migrationOf(resources, MIGRATION_HEAD_GENESIS);

        SafeTx[] memory early = sScript.bundle();
        assertRecord(early, namespace, first, MIGRATION_HEAD_GENESIS);
        vm.roll(block.number + 1000);
        assertEq(abi.encode(sScript.bundle()), abi.encode(early));

        sScript.run();
        assertEq(vm.parseJsonBytes32(vm.readFile(sRecordPath), ".migration"), first);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), first);

        vm.prank(next);
        owned.transferOwnership(address(sSafe));
        bytes32 second = migrationOf(resources, first);
        assertNotEq(second, first);
        assertRecord(sScript.bundle(), namespace, second, first);
    }
}
