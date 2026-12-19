// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";

contract LibDeclaredStateBundleTimelockBatchTest is Test {
    address internal constant CHECKER = address(0xC0FFEE);
    bytes32 internal constant NAMESPACE = keccak256("declared-state-bundle-timelock-test");
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    uint256 internal constant PINNED_BLOCK = 12345;
    uint256 internal constant DELAY_ONE = 1 days;
    uint256 internal constant DELAY_TWO = 3 days;

    IMigrationRegistryV5 internal registry;
    address internal root;
    TimelockController internal timelockOne;
    TimelockController internal timelockTwo;

    function setUp() public {
        registry = IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
        root = makeAddr("root");
        address[] memory proposers = new address[](1);
        proposers[0] = root;
        address[] memory executors = new address[](1);
        timelockOne = new TimelockController(DELAY_ONE, proposers, executors, address(0));
        timelockTwo = new TimelockController(DELAY_TWO, proposers, executors, address(0));
    }

    function externalTimelockBatch(address timelock, DeclaredStatePlan memory planned)
        external
        pure
        returns (TimelockBatch memory)
    {
        return LibDeclaredStateBundle.timelockBatch(timelock, CHECKER, planned, STATE_HASH);
    }

    function externalBuild(DeclaredStatePlan memory planned, TimelockBatch[] memory batches, bytes32[][] memory stale)
        external
        view
        returns (DeclaredStateBundle memory)
    {
        return LibDeclaredStateBundle.build(planned, CHECKER, root, NAMESPACE, STATE_HASH, PINNED_BLOCK, batches, stale);
    }

    function call(address timelock, address target, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            ordering: CallOrdering.Grant, timelock: timelock, target: target, data: data, description: description
        });
    }

    function checks() internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory list = new PreStateCheck[](2);
        list[0] = PreStateCheck({target: address(0xB1), data: hex"bb01", expectedResultHash: keccak256("one")});
        list[1] = PreStateCheck({target: address(0xB2), data: hex"bb02", expectedResultHash: keccak256("two")});
        return list;
    }

    function gatedPlan(address timelock) internal pure returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = call(timelock, address(0xA1), hex"aa01", "first gated");
        calls[1] = call(timelock, address(0xA2), hex"aa02", "second gated");
        return DeclaredStatePlan({calls: calls, checks: checks()});
    }

    /// Direct, gated by one, direct, gated by two: the order the plan interleaves them.
    function mixedPlan() internal view returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](4);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "first direct");
        calls[1] = call(address(timelockOne), address(0xA1), hex"aa01", "gated by one");
        calls[2] = call(address(0), address(0xD2), hex"dd02", "second direct");
        calls[3] = call(address(timelockTwo), address(0xA2), hex"aa02", "gated by two");
        return DeclaredStatePlan({calls: calls, checks: checks()});
    }

    function onlyGatedBy(DeclaredStatePlan memory planned, address timelock)
        internal
        pure
        returns (DeclaredStatePlan memory)
    {
        uint256 count = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock == timelock) count++;
        }
        PlannedCall[] memory calls = new PlannedCall[](count);
        uint256 cursor = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock == timelock) calls[cursor++] = planned.calls[i];
        }
        return DeclaredStatePlan({calls: calls, checks: planned.checks});
    }

    function twoBatches(DeclaredStatePlan memory planned) internal view returns (TimelockBatch[] memory) {
        TimelockBatch[] memory batches = new TimelockBatch[](2);
        batches[0] = this.externalTimelockBatch(address(timelockOne), onlyGatedBy(planned, address(timelockOne)));
        batches[1] = this.externalTimelockBatch(address(timelockTwo), onlyGatedBy(planned, address(timelockTwo)));
        return batches;
    }

    function noStale(uint256 length) internal pure returns (bytes32[][] memory) {
        bytes32[][] memory stale = new bytes32[][](length);
        for (uint256 i = 0; i < length; i++) {
            stale[i] = new bytes32[](0);
        }
        return stale;
    }

    function assertTx(SafeTx memory txn, address to, bytes memory data) internal pure {
        assertEq(txn.to, to);
        assertEq(txn.value, 0);
        assertEq(txn.data, data);
        assertEq(uint8(txn.operation), uint8(Enum.Operation.Call));
    }

    function scheduleData(TimelockBatch memory batch, uint256 delay) internal pure returns (bytes memory) {
        return abi.encodeCall(
            TimelockController.scheduleBatch,
            (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt, delay)
        );
    }

    function registryData() internal view returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: root, namespace: NAMESPACE, migration: MIGRATION_HEAD_GENESIS});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (root, NAMESPACE, keccak256(abi.encode(STATE_HASH, PINNED_BLOCK)), prerequisites, "")
        );
    }

    function testTimelockBatchPutsGuardFirstThenCallsInPlanOrder() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        assertEq(batch.timelock, address(timelockOne));
        assertEq(batch.targets.length, 3);
        assertEq(batch.values.length, 3);
        assertEq(batch.payloads.length, 3);
        assertEq(batch.descriptions.length, 3);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(batch.descriptions[0], "pre-state guard");
        assertEq(batch.targets[1], address(0xA1));
        assertEq(batch.payloads[1], hex"aa01");
        assertEq(batch.descriptions[1], "first gated");
        assertEq(batch.targets[2], address(0xA2));
        assertEq(batch.payloads[2], hex"aa02");
        assertEq(batch.descriptions[2], "second gated");
        for (uint256 i = 0; i < 3; i++) {
            assertEq(batch.values[i], 0);
        }
    }

    function testTimelockBatchSaltBindsExpectedStateHashToTimelock() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        assertEq(batch.salt, keccak256(abi.encode(STATE_HASH, address(timelockOne))));
    }

    function testTimelockBatchIdIsTheTimelocksOwnBatchHash() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        assertEq(
            batch.id,
            timelockOne.hashOperationBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
        );
    }

    function testTimelockBatchSamePlanOnTwoTimelocksHasDistinctSaltsAndIds() external view {
        TimelockBatch memory one = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        TimelockBatch memory two = this.externalTimelockBatch(address(timelockTwo), gatedPlan(address(timelockTwo)));
        assertTrue(one.salt != two.salt);
        assertTrue(one.id != two.id);
    }

    function testTimelockBatchIdTracksTheGuardChecks() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        bytes32 before = this.externalTimelockBatch(address(timelockOne), planned).id;
        planned.checks[1].expectedResultHash = keccak256("drifted");
        assertTrue(this.externalTimelockBatch(address(timelockOne), planned).id != before);
    }

    function testTimelockBatchNoCallsIsGuardOnly() external view {
        DeclaredStatePlan memory planned = DeclaredStatePlan({calls: new PlannedCall[](0), checks: checks()});
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);
        assertEq(batch.targets.length, 1);
        assertEq(batch.targets[0], CHECKER);
    }

    function testTimelockBatchRefusesCallGatedByOtherTimelock() external {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        planned.calls[1].timelock = address(timelockTwo);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.CallGatedByOtherTimelock.selector,
                1,
                address(timelockOne),
                address(timelockTwo),
                address(0xA2),
                hex"aa02"
            )
        );
        this.externalTimelockBatch(address(timelockOne), planned);
    }

    function testTimelockBatchPutsUntaggedCallsAfterItsOwnInPlanOrder() external view {
        PlannedCall[] memory calls = new PlannedCall[](4);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "first untagged");
        calls[1] = call(address(timelockOne), address(0xA1), hex"aa01", "first gated");
        calls[2] = call(address(0), address(0xD2), hex"dd02", "second untagged");
        calls[3] = call(address(timelockOne), address(0xA2), hex"aa02", "second gated");
        DeclaredStatePlan memory planned = DeclaredStatePlan({calls: calls, checks: checks()});

        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        assertEq(batch.targets.length, 5);
        assertEq(batch.payloads.length, 5);
        assertEq(batch.values.length, 5);
        assertEq(batch.descriptions.length, 5);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(batch.targets[1], address(0xA1));
        assertEq(batch.payloads[1], hex"aa01");
        assertEq(batch.descriptions[1], "first gated");
        assertEq(batch.targets[2], address(0xA2));
        assertEq(batch.payloads[2], hex"aa02");
        assertEq(batch.descriptions[2], "second gated");
        assertEq(batch.targets[3], address(0xD1));
        assertEq(batch.payloads[3], hex"dd01");
        assertEq(batch.descriptions[3], "first untagged");
        assertEq(batch.targets[4], address(0xD2));
        assertEq(batch.payloads[4], hex"dd02");
        assertEq(batch.descriptions[4], "second untagged");
        assertEq(
            batch.id,
            timelockOne.hashOperationBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
        );
    }

    function testBuildOrdersGuardDirectCallsCancelsSchedulesThenRecord() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch[] memory batches = twoBatches(planned);
        bytes32[][] memory stale = noStale(2);
        stale[0] = new bytes32[](2);
        stale[0][0] = keccak256("stale one a");
        stale[0][1] = keccak256("stale one b");
        stale[1] = new bytes32[](1);
        stale[1][0] = keccak256("stale two");

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, stale);

        assertEq(bundle.txs.length, 9);
        assertEq(bundle.descriptions.length, 9);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], address(0xD1), hex"dd01");
        assertEq(bundle.descriptions[1], "first direct");
        assertTx(bundle.txs[2], address(0xD2), hex"dd02");
        assertEq(bundle.descriptions[2], "second direct");
        assertTx(bundle.txs[3], address(timelockOne), abi.encodeCall(TimelockController.cancel, (stale[0][0])));
        assertTx(bundle.txs[4], address(timelockOne), abi.encodeCall(TimelockController.cancel, (stale[0][1])));
        assertTx(bundle.txs[5], address(timelockOne), scheduleData(batches[0], DELAY_ONE));
        assertTx(bundle.txs[6], address(timelockTwo), abi.encodeCall(TimelockController.cancel, (stale[1][0])));
        assertTx(bundle.txs[7], address(timelockTwo), scheduleData(batches[1], DELAY_TWO));
        assertTx(bundle.txs[8], address(registry), registryData());
        assertEq(bundle.descriptions[8], "migration registry record");
    }

    function testBuildCancelAndScheduleDescriptionsNameOperationAndTimelock() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch[] memory batches = new TimelockBatch[](1);
        batches[0] = this.externalTimelockBatch(address(timelockOne), planned);
        bytes32[][] memory stale = noStale(1);
        stale[0] = new bytes32[](1);
        stale[0][0] = bytes32(uint256(0xabc));

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, stale);

        assertEq(bundle.txs.length, 4);
        string memory timelockName = vm.toString(address(timelockOne));
        assertEq(
            bundle.descriptions[1],
            string.concat(
                "cancel stale operation 0x0000000000000000000000000000000000000000000000000000000000000abc on timelock ",
                timelockName
            )
        );
        assertEq(
            bundle.descriptions[2],
            string.concat(
                "schedule operation ",
                vm.toString(batches[0].id),
                " on timelock ",
                timelockName,
                ": pre-state guard; first gated; second gated"
            )
        );
    }

    function testBuildScheduleUsesTheLiveMinDelay() external {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch[] memory batches = new TimelockBatch[](1);
        batches[0] = this.externalTimelockBatch(address(timelockOne), planned);
        vm.prank(address(timelockOne));
        timelockOne.updateDelay(5 days);

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, noStale(1));
        assertTx(bundle.txs[1], address(timelockOne), scheduleData(batches[0], 5 days));
    }

    function testBuildScheduleFromProposerSchedulesTheBatchId() external {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch[] memory batches = twoBatches(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, noStale(2));

        vm.startPrank(root);
        (bool successOne, bytes memory reasonOne) = bundle.txs[3].to.call(bundle.txs[3].data);
        (bool successTwo, bytes memory reasonTwo) = bundle.txs[4].to.call(bundle.txs[4].data);
        vm.stopPrank();
        assertEq(reasonOne, "");
        assertTrue(successOne);
        assertEq(reasonTwo, "");
        assertTrue(successTwo);
        assertTrue(timelockOne.isOperationPending(batches[0].id));
        assertEq(timelockOne.getTimestamp(batches[0].id), block.timestamp + DELAY_ONE);
        assertTrue(timelockTwo.isOperationPending(batches[1].id));
        assertEq(timelockTwo.getTimestamp(batches[1].id), block.timestamp + DELAY_TWO);
    }

    function testBuildDirectOnlyHasNoTimelockTxs() external view {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "direct");
        DeclaredStatePlan memory planned = DeclaredStatePlan({calls: calls, checks: checks()});
        DeclaredStateBundle memory bundle = this.externalBuild(planned, new TimelockBatch[](0), noStale(0));
        assertEq(bundle.txs.length, 3);
        assertTx(bundle.txs[1], address(0xD1), hex"dd01");
        assertTx(bundle.txs[2], address(registry), registryData());
        assertEq(bundle.batches.length, 0);
    }

    function testBuildCarriesTheBatches() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch[] memory batches = twoBatches(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, noStale(2));
        assertEq(bundle.batches.length, 2);
        assertEq(bundle.batches[0].id, batches[0].id);
        assertEq(bundle.batches[1].id, batches[1].id);
    }

    function testBuildRefusesTimelockedCallWithoutBatch() external {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch[] memory batches = new TimelockBatch[](1);
        batches[0] = this.externalTimelockBatch(address(timelockOne), onlyGatedBy(planned, address(timelockOne)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.TimelockedCallWithoutBatch.selector,
                3,
                address(timelockTwo),
                address(0xA2),
                hex"aa02"
            )
        );
        this.externalBuild(planned, batches, noStale(1));
    }

    function testExecuteCalldataIsExecuteBatchOfTheScheduledOperation() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        assertEq(
            LibDeclaredStateBundle.executeCalldata(batch),
            abi.encodeCall(
                TimelockController.executeBatch, (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
            )
        );
    }

    function testExecuteJsonShape() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        planned.calls[0].description = "quote \" backslash \\";
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);
        string memory json = LibDeclaredStateBundle.executeJson(vm, batch);
        assertEq(
            json,
            string.concat(
                "{\"chainId\":",
                vm.toString(block.chainid),
                ",\"to\":\"",
                vm.toString(address(timelockOne)),
                "\",\"value\":\"0\",\"operationId\":\"",
                vm.toString(batch.id),
                "\",\"data\":\"",
                vm.toString(LibDeclaredStateBundle.executeCalldata(batch)),
                "\",\"descriptions\":[\"pre-state guard\",\"quote \\\" backslash \\\\\",\"second gated\"]}"
            )
        );
        assertEq(vm.parseJsonUint(json, ".chainId"), block.chainid);
        assertEq(vm.parseJsonAddress(json, ".to"), address(timelockOne));
        assertEq(vm.parseJsonString(json, ".value"), "0");
        assertEq(vm.parseJsonBytes32(json, ".operationId"), batch.id);
        assertEq(vm.parseJsonBytes(json, ".data"), LibDeclaredStateBundle.executeCalldata(batch));
        string[] memory descriptions = vm.parseJsonStringArray(json, ".descriptions");
        assertEq(descriptions.length, 3);
        assertEq(descriptions[1], planned.calls[0].description);
    }

    function testRecordJsonListsEveryOperation() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch[] memory batches = twoBatches(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batches, noStale(2));
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, keccak256("bundle hash"), 7);
        for (uint256 i = 0; i < 2; i++) {
            string memory key = string.concat(".operations[", vm.toString(i), "]");
            assertEq(vm.parseJsonAddress(json, string.concat(key, ".timelock")), batches[i].timelock);
            assertEq(vm.parseJsonBytes32(json, string.concat(key, ".salt")), batches[i].salt);
            assertEq(vm.parseJsonBytes32(json, string.concat(key, ".operationId")), batches[i].id);
        }
        assertEq(vm.parseJsonKeys(json, ".operations[1]").length, 3);
        assertFalse(vm.keyExistsJson(json, ".operations[2]"));
        assertEq(vm.parseJsonStringArray(json, ".descriptions").length, bundle.descriptions.length);
    }

    function testRecordJsonNoOperationsIsEmptyArray() external view {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "direct");
        DeclaredStatePlan memory planned = DeclaredStatePlan({calls: calls, checks: checks()});
        DeclaredStateBundle memory bundle = this.externalBuild(planned, new TimelockBatch[](0), noStale(0));
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, bytes32(0), 0);
        assertTrue(vm.keyExistsJson(json, ".operations"));
        assertFalse(vm.keyExistsJson(json, ".operations[0]"));
    }
}
