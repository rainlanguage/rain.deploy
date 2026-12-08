// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {MigrationRegistry} from "../../../src/concrete/MigrationRegistry.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/lib/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// `DeclaredStateBundleScript.run()` driven against a real Safe v1.4.1 on a
/// Base fork.
contract DeclaredStateBundleScriptTest is Test {
    Safe internal sSafe;
    PreStateChecker internal sChecker;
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
        sChecker = new PreStateChecker();
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, type(MigrationRegistry).creationCode);
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sScript = new ExampleDeclaredStateBundleScript(sSafe, address(sChecker));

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
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = ownerResource(owned, next);
        sScript.setResources(resources);
        writeStaleFiles();

        DeclaredState memory state =
            DeclaredState({chainId: block.chainid, rootSafe: address(sSafe), resources: resources});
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
            to: address(sChecker),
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
                (address(sSafe), sScript.NAMESPACE(), migration, prerequisites, abi.encode(stateHash, block.number))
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
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockCallRecorder recorder = new MockCallRecorder();
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(0),
            target: address(recorder),
            data: "again",
            description: "again"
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
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(ownerResource(owned, address(sSafe)));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.run(), bytes32(0));
        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(address(sSafe), sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function testRunUnauthorisedCallRefusesAndWritesNothing() external {
        address other = makeAddr("other");
        MockOwnable owned = new MockOwnable(other);
        address next = makeAddr("next");
        sScript.setResources(ownerResource(owned, next));
        writeStaleFiles();

        bytes memory data = abi.encodeCall(Ownable.transferOwnership, (next));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.CallNotAuthorisedByRootSafe.selector,
                1,
                address(owned),
                data,
                abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(sSafe))
            )
        );
        sScript.run();
        assertNoFiles();
        assertEq(owned.owner(), other);
    }
}
