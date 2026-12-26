// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Observation, ObservationForm, Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {ReadDeclaration, ReadResourceKind} from "../../../src/concrete/kind/ReadResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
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
abstract contract SafeTxAssertions is Test {
    function assertTxs(SafeTx[] memory actual, SafeTx[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(actual[i].to, expected[i].to);
            assertEq(actual[i].value, expected[i].value);
            assertEq(actual[i].data, expected[i].data);
            assertEq(uint256(actual[i].operation), uint256(expected[i].operation));
        }
    }
}

contract DeclaredStateBundleScriptExpectationsTest is SafeTxAssertions {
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

    function testRunWhoseRehearsalCallFailsRevertsTheSafesOwnGS013NotExpectationUnmet() external {
        useChain(84607);
        (MockLeadingOwned leader, MockFollowingOwned follower, Resource[] memory resources) =
            failingRehearsal(makeAddr("next"), makeAddr("other"));
        sScript.setResources(resources);
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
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

/// `DeclaredStateBundleScript.run()` with a declared read and a timelocked call, against a real Safe v1.4.1 and
/// an OpenZeppelin `TimelockController` on a Base fork.
contract DeclaredStateBundleScriptTimelockExpectationsTest is SafeTxAssertions {
    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");
    bytes internal constant OWNER_CALL = abi.encodeCall(Ownable.owner, ());

    Safe internal sSafe;
    IPreStateChecker internal sChecker;
    IMigrationRegistryV5 internal sRegistry;
    ReadResourceKind internal sReadKind;
    TimelockResourceKind internal sTimelockKind;
    MockPlannedCallsResourceKind internal sMockKind;
    TimelockController internal sTimelock;
    MockOwnable internal sOwned;
    ExampleTimelockBundleScript internal sScript;
    address internal sNewProposer;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;
    string internal sSubgraphPath;

    struct ExpectedBatch {
        address[] targets;
        uint256[] values;
        bytes[] payloads;
        bytes32 salt;
        bytes32 id;
    }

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
        sChecker = IPreStateChecker(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS);
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sReadKind = new ReadResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sTimelock = new TimelockController(DELAY, one(address(sSafe)), one(address(0)), address(0));
        sOwned = new MockOwnable(address(sSafe));
        sNewProposer = makeAddr("newProposer");
        sScript = new ExampleTimelockBundleScript(sSafe);
        bytes32 namespace = sScript.NAMESPACE();
        vm.startPrank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sSafe));
        sRegistry.approveV5(namespace, address(sTimelock));
        vm.stopPrank();
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function rootLineHead() internal view returns (bytes32) {
        return sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE());
    }

    function usePathName(string memory pathName) internal {
        sScript.setPathName(pathName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        sSubgraphPath = string.concat(base, ".subgraph.json");
        writeStaleFiles();
        vm.writeFile(sExecutePath, "stale");
        sScript.setSubgraph(sSubgraphPath);
        writeSubgraph(new bytes32[](0));
    }

    function writeStaleFiles() internal {
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
    }

    function pendingSetKey() internal view returns (bytes32) {
        Observation[] memory observations = sTimelockKind.observe(governance().data);
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) return keccak256(observations[i].data);
        }
        revert("no set");
    }

    /// The subgraph at the fork block, indexing the timelock, with `pending` as its pending set.
    function writeSubgraph(bytes32[] memory pending) internal {
        string memory hints = "";
        for (uint256 i = 0; i < pending.length; i++) {
            hints = string.concat(hints, i == 0 ? "\"" : ",\"", vm.toString(pending[i]), "\"");
        }
        vm.writeFile(
            sSubgraphPath,
            string.concat(
                "{\"block\":",
                vm.toString(block.number),
                ",\"indexed\":[\"",
                vm.toString(address(sTimelock)),
                "\"],\"sets\":{\"",
                vm.toString(address(sTimelock)),
                "\":{\"",
                vm.toString(pendingSetKey()),
                "\":[",
                hints,
                "]}}}"
            )
        );
    }

    function governance() internal view returns (Resource memory) {
        address[] memory proposers = new address[](2);
        proposers[0] = address(sSafe);
        proposers[1] = sNewProposer;
        return sTimelockKind.resource(
            "governance",
            TimelockDeclaration({
                timelock: address(sTimelock),
                codehash: address(sTimelock).codehash,
                minDelay: DELAY,
                proposers: proposers,
                executors: one(address(0)),
                cancellers: one(address(sSafe))
            })
        );
    }

    function proposerCall() internal view returns (bytes memory) {
        return abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, sNewProposer));
    }

    function proposerRead(bool answer) internal view returns (Resource memory) {
        return sReadKind.resource(
            "new-proposer",
            ReadDeclaration({target: address(sTimelock), data: proposerCall(), answer: abi.encode(answer)})
        );
    }

    function vaultOwnerRead(address answer) internal view returns (Resource memory) {
        return sReadKind.resource(
            "vault-owner", ReadDeclaration({target: address(sOwned), data: OWNER_CALL, answer: abi.encode(answer)})
        );
    }

    function declare(Resource[] memory declared) internal returns (bytes32) {
        sScript.setResources(declared);
        return keccak256(
            bytes(
                LibDeclaredState.expectedStateJson(
                    DeclaredState({
                        chainId: block.chainid,
                        rootSafe: address(sSafe),
                        resources: declared,
                        dataSources: new DataSource[](0)
                    })
                )
            )
        );
    }

    function declareGovernanceAlone() internal returns (bytes32) {
        Resource[] memory declared = new Resource[](2);
        declared[0] = governance();
        declared[1] = sMockKind.declaringSafe("root safe", address(sSafe));
        return declare(declared);
    }

    function declareGovernanceAnd(Resource memory read) internal returns (bytes32) {
        Resource[] memory declared = new Resource[](3);
        declared[0] = governance();
        declared[1] = read;
        declared[2] = sMockKind.declaringSafe("root safe", address(sSafe));
        return declare(declared);
    }

    function observed(address target, bytes memory data, bytes memory returnData)
        internal
        pure
        returns (PreStateCheck memory)
    {
        return PreStateCheck({target: target, data: data, expectedResultHash: keccak256(abi.encode(true, returnData))});
    }

    function expecting(address target, bytes memory data, bytes memory answer)
        internal
        pure
        returns (PreStateCheck[] memory)
    {
        PreStateCheck[] memory expectations = new PreStateCheck[](1);
        expectations[0] = observed(target, data, answer);
        return expectations;
    }

    function governanceChecks() internal view returns (PreStateCheck[] memory) {
        address t = address(sTimelock);
        PreStateCheck[] memory checks = new PreStateCheck[](5);
        checks[0] = observed(t, abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(DELAY));
        checks[1] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, address(sSafe))), abi.encode(true));
        checks[2] = observed(t, proposerCall(), abi.encode(false));
        checks[3] = observed(t, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))), abi.encode(true));
        checks[4] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, address(sSafe))), abi.encode(true));
        return checks;
    }

    /// The guard, the grant of the new proposer, the expectations call where any are stated, then the record.
    function expectedBatch(PreStateCheck[] memory expectations, bytes32 stateHash)
        internal
        view
        returns (ExpectedBatch memory)
    {
        uint256 length = expectations.length == 0 ? 3 : 4;
        address[] memory targets = new address[](length);
        bytes[] memory payloads = new bytes[](length);
        targets[0] = address(sChecker);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (governanceChecks()));
        targets[1] = address(sTimelock);
        payloads[1] = abi.encodeCall(IAccessControl.grantRole, (PROPOSER_ROLE, sNewProposer));
        if (expectations.length != 0) {
            targets[2] = address(sChecker);
            payloads[2] = abi.encodeCall(IPreStateChecker.check, (expectations));
        }
        bytes32 salt = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY,
            namespace: sScript.NAMESPACE(),
            migration: MIGRATION_HEAD_GENESIS
        });
        targets[length - 1] = address(sRegistry);
        payloads[length - 1] = abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE(), salt, prerequisites, "")
        );
        uint256[] memory values = new uint256[](length);
        return ExpectedBatch({
            targets: targets,
            values: values,
            payloads: payloads,
            salt: salt,
            id: sTimelock.hashOperationBatch(targets, values, payloads, bytes32(0), salt)
        });
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function scheduleTx(ExpectedBatch memory batch) internal view returns (SafeTx memory) {
        return callTx(
            address(sTimelock),
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt, DELAY)
            )
        );
    }

    function mismatch(PreStateCheck memory expectation, bytes memory liveAnswer) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(
            IPreStateChecker.PreStateMismatch.selector,
            0,
            expectation.target,
            expectation.data,
            expectation.expectedResultHash,
            keccak256(abi.encode(true, liveAnswer))
        );
    }

    /// Run the script, then roll the chain back and apply its bundle from the
    /// Safe: the operation is scheduled and nothing else has happened.
    function scheduleThroughScript() internal returns (bytes32) {
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sBundlePath));
        LibSafeFork.executeBundle(vm, sSafe, txs);
        return vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
    }

    function breakVaultOwnerRead() internal returns (address) {
        address other = makeAddr("other");
        vm.prank(address(sSafe));
        sOwned.transferOwnership(other);
        return other;
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        assertFalse(vm.exists(sExecutePath));
    }

    function testRunTimelockedPlanThatMeetsTheExpectationSchedulesAndTheSimulatedExecuteConverges() external {
        usePathName("expectation-met");
        bytes32 stateHash = declareGovernanceAnd(proposerRead(true));
        ExpectedBatch memory batch =
            expectedBatch(expecting(address(sTimelock), proposerCall(), abi.encode(true)), stateHash);
        SafeTx[] memory expected = new SafeTx[](2);
        expected[0] = callTx(address(sChecker), batch.payloads[0]);
        expected[1] = scheduleTx(batch);
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        string memory record = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(record, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonBytes32(record, ".operation.operationId"), batch.id);
        assertFalse(vm.exists(sExecutePath));
        assertEq(sSafe.nonce(), nonce + 1);
        assertTrue(sTimelock.isOperationDone(batch.id));
        assertTrue(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(rootLineHead(), batch.salt);
    }

    function testRunTimelockedPlanLeavingTheExpectationUnmetFailsTheSimulatedExecuteWithTheCheckersMismatch() external {
        usePathName("expectation-unmet");
        bytes32 stateHash = declareGovernanceAnd(proposerRead(false));
        PreStateCheck[] memory expectations = expecting(address(sTimelock), proposerCall(), abi.encode(false));
        ExpectedBatch memory batch = expectedBatch(expectations, stateHash);
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecuteFailed.selector,
                batch.id,
                mismatch(expectations[0], abi.encode(true))
            )
        );
        sScript.run();

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertFalse(sTimelock.isOperation(batch.id));
        assertFalse(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(rootLineHead(), MIGRATION_HEAD_GENESIS);
    }

    function testWaitingKeepsTheScheduledIdWhileTheExpectationIsStillUnmet() external {
        usePathName("expectation-waiting");
        bytes32 stateHash = declareGovernanceAnd(proposerRead(true));
        bytes32 id = scheduleThroughScript();
        assertEq(id, expectedBatch(expecting(address(sTimelock), proposerCall(), abi.encode(true)), stateHash).id);
        assertTrue(sTimelock.isOperationPending(id));
        assertFalse(sTimelock.isOperationReady(id));
        assertFalse(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.run(), bytes32(0));

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertTrue(sTimelock.isOperationPending(id));
        assertFalse(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testReadyOperationWhoseExpectationFailsAtExecutionRevertsAndWritesNoExecuteFile() external {
        usePathName("expectation-ready-broken");
        declareGovernanceAnd(vaultOwnerRead(address(sSafe)));
        bytes32 id = scheduleThroughScript();
        vm.warp(sTimelock.getTimestamp(id));
        address other = breakVaultOwnerRead();
        writeStaleFiles();

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecuteFailed.selector,
                id,
                mismatch(expecting(address(sOwned), OWNER_CALL, abi.encode(address(sSafe)))[0], abi.encode(other))
            )
        );
        sScript.run();

        assertNoFiles();
        assertTrue(sTimelock.isOperationReady(id));
        assertFalse(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(rootLineHead(), MIGRATION_HEAD_GENESIS);
    }

    function testExecuteFromAnyoneRevertsOnAFailedExpectationAndLeavesEveryTargetAndTheLineUnchanged() external {
        usePathName("expectation-anyone");
        declareGovernanceAnd(vaultOwnerRead(address(sSafe)));
        bytes32 id = scheduleThroughScript();
        vm.warp(sTimelock.getTimestamp(id));
        uint256 snapshot = vm.snapshotState();
        assertEq(sScript.run(), id);
        vm.revertToState(snapshot);
        bytes memory data = vm.parseJsonBytes(vm.readFile(sExecutePath), ".data");
        address other = breakVaultOwnerRead();

        vm.prank(makeAddr("anyone"));
        (bool success, bytes memory reason) = address(sTimelock).call(data);

        assertFalse(success);
        assertEq(
            reason, mismatch(expecting(address(sOwned), OWNER_CALL, abi.encode(address(sSafe)))[0], abi.encode(other))
        );
        assertTrue(sTimelock.isOperationReady(id));
        assertFalse(sTimelock.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(sOwned.owner(), other);
        assertEq(rootLineHead(), MIGRATION_HEAD_GENESIS);
    }

    function testDeclaringAnExpectationMidDelayCancelsThePendingOperationAndSchedulesAnew() external {
        usePathName("expectation-mid-delay");
        bytes32 strayHash = declareGovernanceAlone();
        bytes32 strayId = scheduleThroughScript();
        assertEq(strayId, expectedBatch(new PreStateCheck[](0), strayHash).id);
        assertTrue(sTimelock.isOperationPending(strayId));
        bytes32 stateHash = declareGovernanceAnd(proposerRead(true));
        ExpectedBatch memory batch =
            expectedBatch(expecting(address(sTimelock), proposerCall(), abi.encode(true)), stateHash);
        assertTrue(batch.id != strayId);
        bytes32[] memory pending = new bytes32[](2);
        pending[0] = strayId;
        pending[1] = keccak256(abi.encode(strayHash, MIGRATION_HEAD_GENESIS));
        writeSubgraph(pending);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), batch.payloads[0]);
        expected[1] = callTx(address(sTimelock), abi.encodeCall(TimelockController.cancel, (strayId)));
        expected[2] = scheduleTx(batch);

        SafeTx[] memory txs = sScript.bundle();

        assertTxs(txs, expected);
        LibSafeFork.executeBundle(vm, sSafe, txs);
        assertFalse(sTimelock.isOperation(strayId));
        assertTrue(sTimelock.isOperationPending(batch.id));
    }

    function testDoneOperationWhoseExpectationLaterBreaksRevertsExpectationUnmet() external {
        usePathName("expectation-done-broken");
        declareGovernanceAnd(vaultOwnerRead(address(sSafe)));
        assertNotEq(sScript.run(), bytes32(0));
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertTrue(sTimelock.isOperationDone(id));
        assertEq(sScript.run(), bytes32(0));
        address other = breakVaultOwnerRead();
        writeStaleFiles();
        vm.writeFile(sExecutePath, "stale");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "vault-owner",
                address(sOwned),
                OWNER_CALL,
                abi.encode(address(sSafe)),
                true,
                abi.encode(other)
            )
        );
        sScript.run();

        assertNoFiles();
        assertTrue(sTimelock.isOperationDone(id));
    }
}
