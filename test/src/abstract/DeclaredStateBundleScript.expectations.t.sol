// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {ReadDeclaration, ReadResourceKind} from "../../../src/concrete/kind/ReadResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// Its owner or its leader moves it.
contract MockFollowingOwned {
    address public owner;
    address public leader;

    constructor(address initialOwner) {
        owner = initialOwner;
    }

    function follow(address newLeader) external {
        leader = newLeader;
    }

    function transferOwnership(address newOwner) external {
        require(msg.sender == owner || msg.sender == leader, "not owner or leader");
        owner = newOwner;
    }
}

/// A transfer moves the follower with it, so the owner's own transfer of the follower then fails.
contract MockLeadingOwned {
    address public owner;
    MockFollowingOwned internal immutable FOLLOWER;

    constructor(address initialOwner, MockFollowingOwned follower) {
        owner = initialOwner;
        FOLLOWER = follower;
    }

    function transferOwnership(address newOwner) external {
        require(msg.sender == owner, "not owner");
        owner = newOwner;
        FOLLOWER.transferOwnership(newOwner);
    }
}

/// `DeclaredStateBundleScript.run()` with a declared read, against a real Safe v1.4.1 on a Base fork.
contract DeclaredStateBundleScriptExpectationsTest is Test {
    uint256 internal constant THRESHOLD = 2;
    bytes internal constant OWNER_CALL = abi.encodeCall(Ownable.owner, ());

    Safe internal sSafe;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    ReadResourceKind internal sReadKind;
    MockPlannedCallsResourceKind internal sMockKind;
    ExampleDeclaredStateBundleScript internal sScript;
    string internal sBundlePath;
    string internal sRecordPath;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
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
        sReadKind = new ReadResourceKind();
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

    function ownerResource(string memory label, address owned, address owner) internal view returns (Resource memory) {
        return sOwnerKind.resource(label, OwnerDeclaration({target: owned, owner: owner}));
    }

    function ownerRead(address owned, address answer) internal view returns (Resource memory) {
        return sReadKind.resource(
            "vault-owner", ReadDeclaration({target: owned, data: OWNER_CALL, answer: abi.encode(answer)})
        );
    }

    function rootSafeDeclared() internal view returns (Resource memory) {
        return sMockKind.declaringSafe("root safe", address(sSafe));
    }

    function transferAndRead(MockOwnable owned, address declaredOwner, address readOwner)
        internal
        view
        returns (Resource[] memory)
    {
        Resource[] memory resources = new Resource[](3);
        resources[0] = ownerResource("vault", address(owned), declaredOwner);
        resources[1] = ownerRead(address(owned), readOwner);
        resources[2] = rootSafeDeclared();
        return resources;
    }

    function readAlone(MockOwnable owned, address readOwner) internal view returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = ownerRead(address(owned), readOwner);
        resources[1] = rootSafeDeclared();
        return resources;
    }

    function ownerIs(address owned, address owner) internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] = PreStateCheck({
            target: owned, data: OWNER_CALL, expectedResultHash: keccak256(abi.encode(true, abi.encode(owner)))
        });
        return checks;
    }

    function checkerTx(PreStateCheck[] memory checks) internal pure returns (SafeTx memory) {
        return SafeTx({
            to: LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            value: 0,
            data: abi.encodeCall(IPreStateChecker.check, (checks)),
            operation: Enum.Operation.Call
        });
    }

    function transferTx(address owned, address owner) internal pure returns (SafeTx memory) {
        return SafeTx({
            to: owned,
            value: 0,
            data: abi.encodeCall(Ownable.transferOwnership, (owner)),
            operation: Enum.Operation.Call
        });
    }

    function recordTx(bytes32 migration) internal view returns (SafeTx memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY,
            namespace: sScript.NAMESPACE(),
            migration: MIGRATION_HEAD_GENESIS
        });
        return SafeTx({
            to: address(sRegistry),
            value: 0,
            data: abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), migration, prerequisites, "")
            ),
            operation: Enum.Operation.Call
        });
    }

    function stateHashOf(Resource[] memory resources) internal view returns (bytes32) {
        return keccak256(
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
    }

    function transferAndReadBundle(MockOwnable owned, address next, bytes32 migration)
        internal
        view
        returns (SafeTx[] memory)
    {
        SafeTx[] memory expected = new SafeTx[](4);
        expected[0] = checkerTx(ownerIs(address(owned), address(sSafe)));
        expected[1] = transferTx(address(owned), next);
        expected[2] = checkerTx(ownerIs(address(owned), next));
        expected[3] = recordTx(migration);
        return expected;
    }

    function assertTxs(SafeTx[] memory actual, SafeTx[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(actual[i].to, expected[i].to);
            assertEq(actual[i].value, expected[i].value);
            assertEq(actual[i].data, expected[i].data);
            assertEq(uint256(actual[i].operation), uint256(expected[i].operation));
        }
    }

    function writeStaleFiles() internal {
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
    }

    function assertNothingApplied(uint256 nonce) internal view {
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function testRunDirectPlanThatMeetsTheExpectationWritesTheBundleWithTheExpectationsCall() external {
        useChain(84601);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = transferAndRead(owned, next, next);
        sScript.setResources(resources);
        writeStaleFiles();

        bytes32 stateHash = stateHashOf(resources);
        bytes32 migration = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));
        SafeTx[] memory expected = transferAndReadBundle(owned, next, migration);
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        assertEq(owned.owner(), next);
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), migration);

        string memory bundleJson = vm.readFile(sBundlePath);
        LibSafeTxBuilderJson.requireMatches(vm, bundleJson, address(sSafe), expected);
        assertEq(vm.parseJsonString(bundleJson, ".transactions[0].description"), "pre-state guard");
        assertEq(
            vm.parseJsonString(bundleJson, ".transactions[2].description"),
            string.concat("expectations: vault-owner answers ", vm.toString(abi.encode(next)))
        );
        assertEq(vm.parseJsonString(bundleJson, ".transactions[3].description"), "migration registry record");

        string memory recordJson = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(recordJson, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonBytes32(recordJson, ".expectedStateHash"), stateHash);
        assertEq(vm.parseJsonBytes32(recordJson, ".migration"), migration);
        assertEq(vm.parseJsonStringArray(recordJson, ".descriptions").length, 4);
    }

    function testBundleRehearsalLeavesTheDeclaredTargetsAsTheyWere() external {
        useChain(84602);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        Resource[] memory resources = transferAndRead(owned, next, next);
        sScript.setResources(resources);
        uint256 nonce = sSafe.nonce();

        assertTxs(
            sScript.bundle(),
            transferAndReadBundle(owned, next, keccak256(abi.encode(stateHashOf(resources), MIGRATION_HEAD_GENESIS)))
        );

        assertEq(owned.owner(), address(sSafe));
        assertNothingApplied(nonce);
    }

    function testRunDirectPlanLeavingTheExpectationUnmetRevertsExpectationUnmetAndWritesNothing() external {
        useChain(84603);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        address other = makeAddr("other");
        sScript.setResources(transferAndRead(owned, next, other));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "vault-owner",
                address(owned),
                OWNER_CALL,
                abi.encode(other),
                true,
                abi.encode(next)
            )
        );
        sScript.run();
        assertNoFiles();
        assertEq(owned.owner(), address(sSafe));
        assertNothingApplied(nonce);
    }

    function testRunNoCallsAndUnmetExpectationRevertsExpectationUnmetAndWritesNothing() external {
        useChain(84604);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        sScript.setResources(readAlone(owned, next));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "vault-owner",
                address(owned),
                OWNER_CALL,
                abi.encode(next),
                true,
                abi.encode(address(sSafe))
            )
        );
        sScript.run();
        assertNoFiles();
        assertNothingApplied(nonce);
    }

    function testRunNoCallsAndMetExpectationReturnsZeroAndWritesNothing() external {
        useChain(84605);
        MockOwnable owned = new MockOwnable(address(sSafe));
        sScript.setResources(readAlone(owned, address(sSafe)));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.bundle().length, 0);
        assertEq(sScript.run(), bytes32(0));
        assertNoFiles();
        assertNothingApplied(nonce);
    }

    function failingRehearsal(address next, address other)
        internal
        returns (MockLeadingOwned, MockFollowingOwned, Resource[] memory)
    {
        MockFollowingOwned follower = new MockFollowingOwned(address(sSafe));
        MockLeadingOwned leader = new MockLeadingOwned(address(sSafe), follower);
        follower.follow(address(leader));
        Resource[] memory resources = new Resource[](4);
        resources[0] = ownerResource("leader", address(leader), next);
        resources[1] = ownerResource("follower", address(follower), next);
        resources[2] = ownerRead(address(follower), other);
        resources[3] = rootSafeDeclared();
        return (leader, follower, resources);
    }

    function testBundleWhoseRehearsalCallFailsIsAuthoredWithoutExpectationUnmetAndLeavesTheTargetsAsTheyWere()
        external
    {
        useChain(84606);
        address next = makeAddr("next");
        (MockLeadingOwned leader, MockFollowingOwned follower, Resource[] memory resources) =
            failingRehearsal(next, makeAddr("other"));
        sScript.setResources(resources);
        uint256 nonce = sSafe.nonce();

        PreStateCheck[] memory checks = new PreStateCheck[](2);
        checks[0] = ownerIs(address(leader), address(sSafe))[0];
        checks[1] = ownerIs(address(follower), address(sSafe))[0];
        SafeTx[] memory expected = new SafeTx[](5);
        expected[0] = checkerTx(checks);
        expected[1] = transferTx(address(leader), next);
        expected[2] = transferTx(address(follower), next);
        expected[3] = checkerTx(ownerIs(address(follower), makeAddr("other")));
        expected[4] = recordTx(keccak256(abi.encode(stateHashOf(resources), MIGRATION_HEAD_GENESIS)));

        assertTxs(sScript.bundle(), expected);

        assertEq(leader.owner(), address(sSafe));
        assertEq(follower.owner(), address(sSafe));
        assertNothingApplied(nonce);
    }

    function testRunWhoseRehearsalCallFailsRevertsTheSafeSimulationsExecFailedNotExpectationUnmet() external {
        useChain(84607);
        (MockLeadingOwned leader, MockFollowingOwned follower, Resource[] memory resources) =
            failingRehearsal(makeAddr("next"), makeAddr("other"));
        sScript.setResources(resources);
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(abi.encodeWithSelector(LibSafeFork.ExecFailed.selector, address(sSafe)));
        sScript.run();
        assertNoFiles();
        assertEq(leader.owner(), address(sSafe));
        assertEq(follower.owner(), address(sSafe));
        assertNothingApplied(nonce);
    }

    function testVerifyAcceptsRunArtifactCarryingTheExpectationsCall() external {
        useChain(84608);
        MockOwnable owned = new MockOwnable(address(sSafe));
        address next = makeAddr("next");
        sScript.setResources(transferAndRead(owned, next, next));
        uint256 beforeRun = vm.snapshotState();

        bytes32 authored = sScript.run();
        assertNotEq(authored, bytes32(0));
        vm.revertToState(beforeRun);

        string memory bundleJson = vm.readFile(sBundlePath);
        assertEq(
            vm.parseJsonAddress(bundleJson, ".transactions[2].to"),
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS
        );
        assertEq(
            vm.parseJsonBytes(bundleJson, ".transactions[2].data"),
            abi.encodeCall(IPreStateChecker.check, (ownerIs(address(owned), next)))
        );
        assertEq(sScript.verify(sBundlePath), authored);
    }
}
