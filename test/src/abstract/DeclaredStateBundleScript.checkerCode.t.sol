// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Observation, Resource} from "../../../src/interface/IResourceKind.sol";
import {IMigrationRegistryV5, MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {LibPreStateChecker} from "../../../src/lib/LibPreStateChecker.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

/// `DeclaredStateBundleScript.run()` with a real Safe v1.4.1 and a real
/// `TimelockController` on a Base fork where the pre-state checker's address
/// does not hold the checker.
contract DeclaredStateBundleScriptCheckerCodeTest is Test {
    uint256 internal constant DELAY = 2 days;
    /// STOP: every call succeeds and returns nothing, as at an address without code.
    bytes internal constant OTHER_CODE = hex"00";

    Safe internal sSafe;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    TimelockResourceKind internal sTimelockKind;
    MockPlannedCallsResourceKind internal sMockKind;
    TimelockController internal sTimelock;
    MockOwnable internal sOwned;
    ExampleTimelockBundleScript internal sScript;
    address internal sNext;
    address internal sNewProposer;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;
    string internal sSubgraphPath;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sTimelock = new TimelockController(DELAY, account(address(sSafe)), account(address(0)), address(0));
        sOwned = new MockOwnable(address(sSafe));
        sNext = makeAddr("next");
        sNewProposer = makeAddr("newProposer");
        sScript = new ExampleTimelockBundleScript(sSafe);
        bytes32 namespace = sScript.NAMESPACE();
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sSafe));
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sTimelock));
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function usePathName(string memory pathName) internal {
        sScript.setPathName(pathName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        sSubgraphPath = string.concat(base, ".subgraph.json");
        sScript.setSubgraph(sSubgraphPath);
        writeSubgraph(new bytes32[](0));
        writeStaleFiles();
    }

    function writeStaleFiles() internal {
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        vm.writeFile(sExecutePath, "stale");
    }

    function writeSubgraph(bytes32[] memory pending) internal {
        Observation[] memory observations = sTimelockKind.observe(governance().data);
        bytes32 key = abi.decode(observations[observations.length - 1].data, (bytes32));
        vm.writeFile(
            sSubgraphPath,
            string.concat(
                "{\"block\":",
                vm.toString(block.number),
                ",\"indexed\":[",
                LibSubgraphSnapshotFile.indexedTarget(address(sTimelock)),
                "],\"sets\":{",
                LibSubgraphSnapshotFile.set(address(sTimelock), key, pending),
                "}}"
            )
        );
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        assertFalse(vm.exists(sExecutePath));
    }

    function account(address only) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = only;
        return list;
    }

    function declare(Resource memory resource) internal {
        Resource[] memory resources = new Resource[](2);
        resources[0] = resource;
        resources[1] = sMockKind.declaringSafe("root safe", address(sSafe));
        sScript.setResources(resources);
    }

    function vault(address owner) internal view returns (Resource memory) {
        return sOwnerKind.resource("vault", OwnerDeclaration({target: address(sOwned), owner: owner}));
    }

    /// The timelock as deployed, plus a proposer it has yet to grant: the
    /// plan is the timelock's own `grantRole`, called by the timelock.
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
                executors: account(address(0)),
                cancellers: account(address(sSafe))
            })
        );
    }

    /// Whatever the fork holds at the checker's address, it holds no code
    /// after this. An account without code hashes to zero when it has neither
    /// balance nor nonce, and to the empty string otherwise.
    function withoutCheckerCode() internal returns (bytes32) {
        address checker = LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS;
        vm.etch(checker, "");
        return checker.balance == 0 && vm.getNonce(checker) == 0 ? bytes32(0) : keccak256("");
    }

    function withOtherCheckerCode() internal returns (bytes32) {
        vm.etch(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS, OTHER_CODE);
        return keccak256(OTHER_CODE);
    }

    function expectRefusal(bytes32 actualCodeHash) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibPreStateChecker.UnexpectedPreStateCheckerCodeHash.selector,
                LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
                LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH,
                actualCodeHash
            )
        );
    }

    function assertNothingApplied(uint256 nonce) internal view {
        assertNoFiles();
        assertEq(sOwned.owner(), address(sSafe));
        assertFalse(sTimelock.hasRole(sTimelock.PROPOSER_ROLE(), sNewProposer));
        assertEq(sSafe.nonce(), nonce);
        assertEq(sRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, sScript.NAMESPACE()), MIGRATION_HEAD_GENESIS);
    }

    function assertDirectSafeCallPlanRefused(bytes32 actualCodeHash) internal {
        declare(vault(sNext));
        uint256 nonce = sSafe.nonce();

        expectRefusal(actualCodeHash);
        sScript.run();

        assertNothingApplied(nonce);
    }

    function testDirectSafeCallPlanIsRefusedAndWritesNothingWithoutCheckerCode() external {
        usePathName("checker-absent-direct");
        assertDirectSafeCallPlanRefused(withoutCheckerCode());
    }

    function testDirectSafeCallPlanIsRefusedAndWritesNothingWithOtherCodeAtTheCheckerAddress() external {
        usePathName("checker-other-direct");
        assertDirectSafeCallPlanRefused(withOtherCheckerCode());
    }

    function assertTimelockSelfCallPlanRefused(bytes32 actualCodeHash) internal {
        declare(governance());
        uint256 nonce = sSafe.nonce();

        expectRefusal(actualCodeHash);
        sScript.run();

        assertNothingApplied(nonce);
    }

    function testTimelockSelfCallPlanIsRefusedAndWritesNothingWithoutCheckerCode() external {
        usePathName("checker-absent-timelock");
        assertTimelockSelfCallPlanRefused(withoutCheckerCode());
    }

    function testTimelockSelfCallPlanIsRefusedAndWritesNothingWithOtherCodeAtTheCheckerAddress() external {
        usePathName("checker-other-timelock");
        assertTimelockSelfCallPlanRefused(withOtherCheckerCode());
    }

    function assertEmptyPlanNotRefused() internal {
        declare(vault(address(sSafe)));
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.bundle().length, 0);
        assertEq(sScript.run(), bytes32(0));

        assertNothingApplied(nonce);
    }

    function testEmptyPlanIsNotRefusedAndRemovesEarlierFilesWithoutCheckerCode() external {
        usePathName("checker-absent-empty");
        withoutCheckerCode();
        assertEmptyPlanNotRefused();
    }

    function testEmptyPlanIsNotRefusedAndRemovesEarlierFilesWithOtherCodeAtTheCheckerAddress() external {
        usePathName("checker-other-empty");
        withOtherCheckerCode();
        assertEmptyPlanNotRefused();
    }

    /// The grant scheduled by the script's own bundle while the checker is
    /// deployed.
    function scheduleWithTheCheckerDeployed() internal returns (bytes32) {
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/PreStateChecker.sol/PreStateChecker.json"));
        }
        declare(governance());
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sBundlePath));
        vm.recordLogs();
        LibSafeFork.executeBundle(vm, sSafe, txs);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 id = bytes32(0);
        bytes32[] memory pending = new bytes32[](2);
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter != address(sTimelock)) continue;
            if (logs[i].topics[0] == TimelockController.CallScheduled.selector) {
                id = logs[i].topics[1];
            }
            if (logs[i].topics[0] == TimelockController.CallSalt.selector) {
                pending[0] = logs[i].topics[1];
                pending[1] = abi.decode(logs[i].data, (bytes32));
            }
        }
        assertEq(pending[0], id);
        writeSubgraph(pending);
        writeStaleFiles();
        return id;
    }

    function assertScheduledOperationRefused(bytes32 id, bytes32 actualCodeHash) internal {
        uint256 nonce = sSafe.nonce();

        expectRefusal(actualCodeHash);
        sScript.run();

        assertNoFiles();
        assertTrue(sTimelock.isOperationPending(id));
        assertFalse(sTimelock.hasRole(sTimelock.PROPOSER_ROLE(), sNewProposer));
        assertEq(sSafe.nonce(), nonce);
    }

    function testWaitingOperationIsRefusedWithoutCheckerCode() external {
        usePathName("checker-absent-waiting");
        bytes32 id = scheduleWithTheCheckerDeployed();
        assertTrue(sTimelock.isOperationPending(id));
        assertFalse(sTimelock.isOperationReady(id));
        assertScheduledOperationRefused(id, withoutCheckerCode());
    }

    function testWaitingOperationIsRefusedWithOtherCodeAtTheCheckerAddress() external {
        usePathName("checker-other-waiting");
        bytes32 id = scheduleWithTheCheckerDeployed();
        assertTrue(sTimelock.isOperationPending(id));
        assertFalse(sTimelock.isOperationReady(id));
        assertScheduledOperationRefused(id, withOtherCheckerCode());
    }

    function testReadyOperationIsRefusedAndNotExecutedWithoutCheckerCode() external {
        usePathName("checker-absent-ready");
        bytes32 id = scheduleWithTheCheckerDeployed();
        vm.warp(sTimelock.getTimestamp(id));
        assertTrue(sTimelock.isOperationReady(id));
        assertScheduledOperationRefused(id, withoutCheckerCode());
    }

    function testReadyOperationIsRefusedAndNotExecutedWithOtherCodeAtTheCheckerAddress() external {
        usePathName("checker-other-ready");
        bytes32 id = scheduleWithTheCheckerDeployed();
        vm.warp(sTimelock.getTimestamp(id));
        assertTrue(sTimelock.isOperationReady(id));
        assertScheduledOperationRefused(id, withOtherCheckerCode());
    }
}
