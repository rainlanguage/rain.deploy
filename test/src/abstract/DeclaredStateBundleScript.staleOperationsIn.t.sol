// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";

/// `staleOperationsIn` over synthetic `CallScheduled` logs: an operation is
/// stale when it is still pending and it is not the batch's own, whoever
/// scheduled it.
contract DeclaredStateBundleScriptStaleOperationsInTest is Test {
    uint256 internal constant DELAY = 2 days;
    address internal constant CHECKER = LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS;

    TimelockController internal sTimelock;
    ExampleTimelockBundleScript internal sScript;
    address internal sTarget;

    function setUp() public {
        address[] memory accounts = new address[](1);
        accounts[0] = address(this);
        sTimelock = new TimelockController(DELAY, accounts, accounts, address(0));
        sScript = new ExampleTimelockBundleScript(Safe(payable(makeAddr("safe"))));
        sTarget = address(new MockCallRecorder());
    }

    /// Schedules a single call distinguished by `salt` and returns its id.
    function schedule(bytes32 salt) internal returns (bytes32) {
        sTimelock.schedule(sTarget, 0, "", bytes32(0), salt, DELAY);
        return sTimelock.hashOperation(sTarget, 0, "", bytes32(0), salt);
    }

    function done(bytes32 salt) internal returns (bytes32) {
        bytes32 id = schedule(salt);
        vm.warp(block.timestamp + DELAY);
        sTimelock.execute(sTarget, 0, "", bytes32(0), salt);
        return id;
    }

    function scheduledLog(bytes32 id, uint256 index, address target) internal view returns (VmSafe.EthGetLogs memory) {
        bytes32[] memory topics = new bytes32[](3);
        topics[0] = TimelockController.CallScheduled.selector;
        topics[1] = id;
        topics[2] = bytes32(index);
        return VmSafe.EthGetLogs({
            emitter: address(sTimelock),
            topics: topics,
            data: abi.encode(target, uint256(0), bytes(""), bytes32(0), DELAY),
            blockHash: bytes32(0),
            blockNumber: 0,
            transactionHash: bytes32(0),
            transactionIndex: 0,
            logIndex: 0,
            removed: false
        });
    }

    function batch(bytes32 id) internal view returns (TimelockBatch memory) {
        TimelockBatch memory b;
        b.timelock = address(sTimelock);
        b.id = id;
        return b;
    }

    function one(VmSafe.EthGetLogs memory log) internal pure returns (VmSafe.EthGetLogs[] memory) {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](1);
        logs[0] = log;
        return logs;
    }

    function stale(VmSafe.EthGetLogs[] memory logs) internal view returns (bytes32[] memory) {
        return sScript.exposedStaleOperationsIn(batch(keccak256("batch")), logs);
    }

    function testPendingOperationIsStale() external {
        bytes32 id = schedule("a");

        bytes32[] memory ids = stale(one(scheduledLog(id, 0, CHECKER)));

        assertEq(ids.length, 1);
        assertEq(ids[0], id);
    }

    function testDoneOperationIsNotStale() external {
        bytes32 id = done("a");
        assertTrue(sTimelock.isOperationDone(id));

        assertEq(stale(one(scheduledLog(id, 0, CHECKER))).length, 0);
    }

    function testUnsetOperationIsNotStale() external view {
        assertEq(stale(one(scheduledLog(keccak256("never scheduled"), 0, CHECKER))).length, 0);
    }

    function testOperationWithAnotherIndexZeroTargetIsStale() external {
        bytes32 id = schedule("a");

        bytes32[] memory ids = stale(one(scheduledLog(id, 0, makeAddr("other"))));

        assertEq(ids.length, 1);
        assertEq(ids[0], id);
    }

    function testNonZeroIndexLogAloneIsNotStale() external {
        bytes32 id = schedule("a");

        assertEq(stale(one(scheduledLog(id, 1, CHECKER))).length, 0);
    }

    function testTheBatchsOwnOperationIsNotStale() external {
        bytes32 id = schedule("a");

        assertEq(sScript.exposedStaleOperationsIn(batch(id), one(scheduledLog(id, 0, CHECKER))).length, 0);
    }

    /// A batch logs one `CallScheduled` per call, so an id repeats; it is
    /// cancelled once.
    function testDuplicateLogsSelectTheOperationOnce() external {
        bytes32 id = schedule("a");
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](3);
        logs[0] = scheduledLog(id, 0, CHECKER);
        logs[1] = scheduledLog(id, 1, makeAddr("other"));
        logs[2] = scheduledLog(id, 0, CHECKER);

        bytes32[] memory ids = stale(logs);

        assertEq(ids.length, 1);
        assertEq(ids[0], id);
    }

    /// Every pending operation but the batch's own survives, in log order.
    function testMixedLogsSelectOnlyTheStaleInLogOrder() external {
        bytes32 first = schedule("first");
        bytes32 second = schedule("second");
        bytes32 unrelated = schedule("unrelated");
        bytes32 own = schedule("own");
        bytes32 executed = done("executed");
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](6);
        logs[0] = scheduledLog(second, 0, CHECKER);
        logs[1] = scheduledLog(unrelated, 0, makeAddr("other"));
        logs[2] = scheduledLog(own, 0, CHECKER);
        logs[3] = scheduledLog(executed, 0, CHECKER);
        logs[4] = scheduledLog(first, 0, CHECKER);
        logs[5] = scheduledLog(second, 0, CHECKER);

        bytes32[] memory ids = sScript.exposedStaleOperationsIn(batch(own), logs);

        assertEq(ids.length, 3);
        assertEq(ids[0], second);
        assertEq(ids[1], unrelated);
        assertEq(ids[2], first);
    }

    function testNoLogsNoStale() external view {
        assertEq(stale(new VmSafe.EthGetLogs[](0)).length, 0);
    }
}
