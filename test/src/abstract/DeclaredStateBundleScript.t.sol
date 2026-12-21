// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {PlannedCall, Resource, SafetyRule} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState, LibDeclaredState, ReleasedRecordRef} from "../../../src/lib/LibDeclaredState.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ConventionDeclaredStateBundleScript} from "../../concrete/ConventionDeclaredStateBundleScript.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";
import {LibSafetyRuleBuild} from "../../lib/LibSafetyRuleBuild.sol";

/// `DeclaredStateBundleScript.run()` driven against a real Safe v1.4.1 on a
/// Base fork.
contract DeclaredStateBundleScriptTest is Test {
    Safe internal sSafe;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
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
        if (vm.exists(sBundlePath)) vm.removeFile(sBundlePath);
        if (vm.exists(sRecordPath)) vm.removeFile(sRecordPath);
    }

    function ownerResource(MockOwnable owned, address owner) internal view returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = sOwnerKind.resource("vault", OwnerDeclaration({target: address(owned), owner: owner}));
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
            chainId: block.chainid,
            rootSafe: address(sSafe),
            releasedRecords: new ReleasedRecordRef[](0),
            safetyRules: new SafetyRule[](0),
            resources: resources
        });
        bytes32 stateHash = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        bytes32 migration = keccak256(abi.encode(stateHash, block.number));
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] = PreStateCheck({
            target: address(owned),
            data: abi.encodeCall(Ownable.owner, ()),
            expectedResultHash: keccak256(abi.encode(true, abi.encode(address(sSafe))))
        });
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: address(sSafe), namespace: sScript.NAMESPACE(), migration: MIGRATION_HEAD_GENESIS});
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
                (address(sSafe), sScript.NAMESPACE(), migration, prerequisites, "")
            ),
            operation: Enum.Operation.Call
        });
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        assertEq(owned.owner(), next);
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sRegistry.headV5(address(sSafe), sScript.NAMESPACE()), migration);
        assertEq(sRegistry.appliedV5(address(sSafe), sScript.NAMESPACE(), migration), block.timestamp);
        assertEq(sRegistry.appliedByV5(address(sSafe), sScript.NAMESPACE(), migration), address(sSafe));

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
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("always", "", calls);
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
        assertEq(sRegistry.headV5(address(sSafe), sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function testRunUnauthorisedCallRefusesAndWritesNothing() external {
        useChain(84534);
        address other = makeAddr("other");
        MockOwnable owned = new MockOwnable(other);
        address next = makeAddr("next");
        sScript.setResources(ownerResource(owned, next));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(bytes("GS013"));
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

    function testConventionNamespaceInRegistryRecordAndPrerequisite() external {
        vm.chainId(84529);
        bytes32 namespace = keccak256("rain.deploy.declared-state");
        ConventionDeclaredStateBundleScript script = new ConventionDeclaredStateBundleScript(sSafe);
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = ownerResource(owned, makeAddr("next"));
        script.setResources(resources);

        bytes32 prior = keccak256("prior");
        Prerequisite[] memory genesis = new Prerequisite[](1);
        genesis[0] = Prerequisite({writer: address(sSafe), namespace: namespace, migration: MIGRATION_HEAD_GENESIS});
        vm.prank(address(sSafe));
        sRegistry.applyMigrationV5(address(sSafe), namespace, prior, genesis, "");

        DeclaredState memory state = DeclaredState({
            chainId: block.chainid,
            rootSafe: address(sSafe),
            releasedRecords: new ReleasedRecordRef[](0),
            safetyRules: new SafetyRule[](0),
            resources: resources
        });
        bytes32 migration =
            keccak256(abi.encode(keccak256(bytes(LibDeclaredState.expectedStateJson(state))), block.number));
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: address(sSafe), namespace: namespace, migration: prior});

        SafeTx[] memory txs = script.bundle();
        assertEq(txs.length, 3);
        assertEq(txs[2].to, address(sRegistry));
        assertEq(
            txs[2].data,
            abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5, (address(sSafe), namespace, migration, prerequisites, "")
            )
        );

        vm.prank(address(sSafe));
        (bool success,) = txs[2].to.call(txs[2].data);
        assertTrue(success);
        assertEq(sRegistry.headV5(address(sSafe), namespace), migration);
    }

    function testRunRecordsExpectedStateHashCoveringDeclaredSafetyRules() external {
        useChain(84538);
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = ownerResource(owned, makeAddr("next"));
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(makeAddr("deployKey")));
        sScript.setResources(resources);
        sScript.setSafetyRules(rules);
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid,
            rootSafe: address(sSafe),
            releasedRecords: new ReleasedRecordRef[](0),
            safetyRules: rules,
            resources: resources
        });
        bytes32 withRules = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        state.safetyRules = new SafetyRule[](0);
        bytes32 withoutRules = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));

        sScript.run();

        bytes32 recorded = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".expectedStateHash");
        assertEq(recorded, withRules);
        assertTrue(recorded != withoutRules);
    }

    function testRunRevertsWhenADeclaredSafetyRuleFails() external {
        useChain(84539);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address deployKey = makeAddr("deployKey");
        sScript.setResources(ownerResource(owned, deployKey));
        sScript.setSafetyRules(LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(deployKey)));

        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "vault", "deploy key holds authority")
        );
        sScript.run();
        assertNoFiles();
    }
}
