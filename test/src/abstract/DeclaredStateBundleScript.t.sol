// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Observation, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {SafePolicyDeclaration, SafePolicyResourceKind} from "../../../src/concrete/kind/SafePolicyResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibRootSafeReach} from "../../../src/lib/LibRootSafeReach.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ConventionDeclaredStateBundleScript} from "../../concrete/ConventionDeclaredStateBundleScript.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// `DeclaredStateBundleScript.run()` driven against a real Safe v1.4.1 on a
/// Base fork.
contract DeclaredStateBundleScriptTest is Test {
    uint256 internal constant THRESHOLD = 2;

    Safe internal sSafe;
    address[] internal sOwners;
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
        sOwners = owners;
        sSafe = LibForkSafe.deploy(owners, THRESHOLD);
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, type(PreStateChecker).creationCode);
        }
        assertEq(
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.codehash,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH
        );
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sScript = new ExampleDeclaredStateBundleScript(sSafe);
        bytes32 namespace = sScript.NAMESPACE();
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sSafe));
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
        if (vm.exists(sBundlePath)) vm.removeFile(sBundlePath);
        if (vm.exists(sRecordPath)) vm.removeFile(sRecordPath);
    }

    function rootSafeDeclared() internal view returns (Resource memory) {
        return sMockKind.declaringSafe("root safe", address(sSafe));
    }

    function ownerResource(MockOwnable owned, address owner) internal view returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = sOwnerKind.resource("vault", OwnerDeclaration({target: address(owned), owner: owner}));
        resources[1] = rootSafeDeclared();
        return resources;
    }

    function writeStaleFiles() internal {
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
    }

    function testRunExecutesWritesBothFilesAndRecordsMigration() external {
        useChain(84537);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = ownerResource(owned, next);
        sScript.setResources(resources);
        writeStaleFiles();

        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: address(sSafe), resources: resources, dataSources: new DataSource[](0)
        });
        bytes32 stateHash = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        bytes32 migration = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] = PreStateCheck({
            target: address(owned),
            data: abi.encodeCall(Ownable.owner, ()),
            expectedResultHash: keccak256(abi.encode(true, abi.encode(address(sSafe))))
        });
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY,
            namespace: sScript.NAMESPACE(),
            migration: MIGRATION_HEAD_GENESIS
        });
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = SafeTx({
            to: LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            value: 0,
            data: abi.encodeCall(IPreStateChecker.check, (checks)),
            operation: Enum.Operation.Call
        });
        expected[1] = SafeTx({
            to: address(owned),
            value: 0,
            data: abi.encodeCall(Ownable.transferOwnership, (next)),
            operation: Enum.Operation.Call
        });
        expected[2] = SafeTx({
            to: address(sRegistry),
            value: 0,
            data: abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), migration, prerequisites, "")
            ),
            operation: Enum.Operation.Call
        });
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        assertEq(owned.owner(), next);
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), migration);
        assertEq(
            sRegistry.appliedV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), migration), block.timestamp
        );
        assertEq(
            sRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), migration), address(sSafe)
        );
        assertEq(sRegistry.headV5(address(sSafe), sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);

        string memory bundleJson = vm.readFile(sBundlePath);
        LibSafeTxBuilderJson.requireMatches(vm, bundleJson, address(sSafe), expected);
        assertEq(vm.parseJsonString(bundleJson, ".meta.name"), sScript.ROUND());
        assertEq(vm.parseJsonString(bundleJson, ".transactions[0].description"), "pre-state guard");
        assertEq(
            vm.parseJsonString(bundleJson, ".transactions[1].description"),
            string.concat("transfer ownership of vault to ", Strings.toHexString(next))
        );
        assertEq(vm.parseJsonString(bundleJson, ".transactions[2].description"), "migration registry record");

        string memory recordJson = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(recordJson, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonUint(recordJson, ".nonce"), nonce);
        assertEq(vm.parseJsonUint(recordJson, ".pinnedBlock"), block.number);
        assertEq(vm.parseJsonBytes32(recordJson, ".expectedStateHash"), stateHash);
        assertEq(vm.parseJsonBytes32(recordJson, ".migration"), migration);
        assertEq(vm.parseJsonStringArray(recordJson, ".descriptions").length, 3);
    }

    function testRunReplanNotEmptyWritesNothing() external {
        useChain(84536);
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockCallRecorder recorder = new MockCallRecorder();
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: address(recorder),
            data: "again",
            description: "again",
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        Resource[] memory resources = new Resource[](2);
        resources[0] = kind.resource("always", "", calls);
        resources[1] = rootSafeDeclared();
        sScript.setResources(resources);
        writeStaleFiles();

        vm.expectRevert(abi.encodeWithSelector(DeclaredStateBundleScript.ReplanNotEmpty.selector, 1));
        sScript.run();
        assertNoFiles();
    }

    function testRunEmptyPlanReturnsZeroAndWritesNothing() external {
        useChain(84535);
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(ownerResource(owned, address(sSafe)));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.bundle().length, 0);
        assertEq(sScript.run(), bytes32(0));
        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function testRunUnauthorisedCallRefusesAndWritesNothing() external {
        useChain(84534);
        address other = makeAddr("other");
        MockOwnable owned = new MockOwnable(other);
        address next = makeAddr("next");
        sScript.setResources(ownerResource(owned, next));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(owned), other));
        sScript.run();
        assertNoFiles();
        assertEq(owned.owner(), other);
        assertEq(sSafe.nonce(), nonce);
    }

    function testQueueSafeIsRootSafe() external view {
        assertEq(sScript.queueSafe(), address(sSafe));
    }

    function testVerifyAcceptsRunArtifactAtLiveState() external {
        useChain(84533);
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(ownerResource(owned, makeAddr("next")));
        uint256 beforeRun = vm.snapshotState();

        bytes32 authored = sScript.run();
        assertNotEq(authored, bytes32(0));
        vm.revertToState(beforeRun);

        assertEq(sScript.verify(sBundlePath), authored);
    }

    function testVerifyRefusesChangedDeclaration() external {
        useChain(84532);
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(ownerResource(owned, makeAddr("next")));
        uint256 beforeRun = vm.snapshotState();

        sScript.run();
        vm.revertToState(beforeRun);
        sScript.setResources(ownerResource(owned, makeAddr("other")));

        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "data"));
        sScript.verify(sBundlePath);
    }

    function testVerifyRefusesArtifactOnceApplied() external {
        useChain(84531);
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(ownerResource(owned, makeAddr("next")));

        sScript.run();

        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "txCount"));
        sScript.verify(sBundlePath);
    }

    function testConventionPathsAndName() external {
        vm.chainId(84530);
        ConventionDeclaredStateBundleScript script = new ConventionDeclaredStateBundleScript(sSafe);
        assertEq(script.exposedArtifactPath(), "out/84530-declared-state.json");
        assertEq(script.exposedRecordPath(), "out/84530-declared-state.record.json");
        assertEq(script.exposedBundleName(), "declared-state");
    }

    function testStatedNamespaceInRegistryRecordAndPrerequisite() external {
        vm.chainId(84529);
        ConventionDeclaredStateBundleScript script = new ConventionDeclaredStateBundleScript(sSafe);
        bytes32 namespace = script.CONVENTION_NAMESPACE();
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sSafe));
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = ownerResource(owned, makeAddr("next"));
        script.setResources(resources);

        bytes32 prior = keccak256("prior");
        Prerequisite[] memory genesis = new Prerequisite[](1);
        genesis[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: namespace, migration: MIGRATION_HEAD_GENESIS
        });
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.applyMigrationV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace, prior, genesis, "");

        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: address(sSafe), resources: resources, dataSources: new DataSource[](0)
        });
        bytes32 migration = keccak256(abi.encode(keccak256(bytes(LibDeclaredState.expectedStateJson(state))), prior));
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: namespace, migration: prior});

        SafeTx[] memory txs = script.bundle();
        assertEq(txs.length, 3);
        assertEq(txs[2].to, address(sRegistry));
        assertEq(
            txs[2].data,
            abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration, prerequisites, "")
            )
        );

        vm.prank(address(sSafe));
        (bool success,) = txs[2].to.call(txs[2].data);
        assertTrue(success);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, namespace), migration);
    }

    function safeAsDeployed() internal returns (Resource memory) {
        return new SafePolicyResourceKind()
            .resource(
                "root safe",
                SafePolicyDeclaration({
                safe: payable(address(sSafe)),
                owners: sOwners,
                threshold: THRESHOLD,
                modules: new address[](0),
                guard: address(0),
                fallbackHandler: address(0),
                fallbackHandlerCodehash: bytes32(0)
            })
            );
    }

    function ownerCheck(MockOwnable owned, address owner) internal pure returns (PreStateCheck memory) {
        return PreStateCheck({
            target: address(owned),
            data: abi.encodeCall(Ownable.owner, ()),
            expectedResultHash: keccak256(abi.encode(true, abi.encode(owner)))
        });
    }

    /// What `resource` observes, as the chain answers now, followed by `last`.
    function observedThen(Resource memory resource, PreStateCheck memory last)
        internal
        view
        returns (PreStateCheck[] memory)
    {
        Observation[] memory observations = resource.kind.observe(resource.data);
        PreStateCheck[] memory checks = new PreStateCheck[](observations.length + 1);
        for (uint256 i = 0; i < observations.length; i++) {
            (bool success, bytes memory returnData) = observations[i].target.staticcall(observations[i].data);
            checks[i] = PreStateCheck({
                target: observations[i].target,
                data: observations[i].data,
                expectedResultHash: keccak256(abi.encode(success, returnData))
            });
        }
        checks[observations.length] = last;
        return checks;
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function recordTx(bytes32 migration) internal view returns (SafeTx memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY,
            namespace: sScript.NAMESPACE(),
            migration: MIGRATION_HEAD_GENESIS
        });
        return callTx(
            address(sRegistry),
            abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), migration, prerequisites, "")
            )
        );
    }

    function testRunUndeclaredRootSafeRefusesAndWritesNothing() external {
        useChain(84528);
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = new Resource[](1);
        resources[0] = sOwnerKind.resource("vault", OwnerDeclaration({target: address(owned), owner: makeAddr("next")}));
        sScript.setResources(resources);
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.RootSafeNotDeclared.selector, address(sSafe)));
        sScript.run();

        assertNoFiles();
        assertEq(owned.owner(), address(sSafe));
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function testRunRootSafeDeclaredAsDeployedByTheSafePolicyKindExecutesAndWritesThePlannedChange() external {
        useChain(84527);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = new Resource[](2);
        resources[0] = safeAsDeployed();
        resources[1] = sOwnerKind.resource("vault", OwnerDeclaration({target: address(owned), owner: next}));
        sScript.setResources(resources);
        writeStaleFiles();

        bytes32 stateHash = keccak256(
            bytes(
                LibDeclaredState.expectedStateJson(
                    DeclaredState({
                        chainId: block.chainid,
                        rootSafe: address(sSafe),
                        resources: resources,
                        dataSources: new DataSource[](0)
                    })
                )
            )
        );
        bytes32 migration = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            abi.encodeCall(IPreStateChecker.check, (observedThen(resources[0], ownerCheck(owned, address(sSafe)))))
        );
        expected[1] = callTx(address(owned), abi.encodeCall(Ownable.transferOwnership, (next)));
        expected[2] = recordTx(migration);
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        assertEq(owned.owner(), next);
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sSafe.getOwners(), sOwners);
        assertEq(sSafe.getThreshold(), THRESHOLD);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), migration);
        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        string memory recordJson = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(recordJson, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonBytes32(recordJson, ".expectedStateHash"), stateHash);
        assertEq(vm.parseJsonBytes32(recordJson, ".migration"), migration);
    }
}
