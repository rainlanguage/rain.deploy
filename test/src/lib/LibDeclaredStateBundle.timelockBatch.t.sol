// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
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
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        registry.approveV5(NAMESPACE, root);
        address[] memory proposers = new address[](1);
        proposers[0] = root;
        address[] memory executors = new address[](1);
        timelockOne = new TimelockController(DELAY_ONE, proposers, executors, address(0));
        timelockTwo = new TimelockController(DELAY_TWO, proposers, executors, address(0));
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        registry.approveV5(NAMESPACE, address(timelockOne));
    }

    function externalTimelockBatch(address timelock, DeclaredStatePlan memory planned)
        external
        view
        returns (TimelockBatch memory)
    {
        return LibDeclaredStateBundle.timelockBatch(timelock, CHECKER, planned, NAMESPACE, STATE_HASH);
    }

    function externalBuild(DeclaredStatePlan memory planned, TimelockBatch memory batch)
        external
        view
        returns (DeclaredStateBundle memory)
    {
        return LibDeclaredStateBundle.build(planned, CHECKER, root, NAMESPACE, STATE_HASH, PINNED_BLOCK, batch);
    }

    function externalSoleTimelock(DeclaredStatePlan memory planned) external pure returns (address) {
        return LibDeclaredStateBundle.soleTimelock(planned);
    }

    function call(address timelock, address target, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: timelock,
            target: target,
            data: data,
            description: description,
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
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
        return DeclaredStatePlan({
            calls: calls,
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
    }

    /// Direct, gated, direct, gated: the order the plan interleaves them.
    function mixedPlan() internal view returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](4);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "first direct");
        calls[1] = call(address(timelockOne), address(0xA1), hex"aa01", "first gated");
        calls[2] = call(address(0), address(0xD2), hex"dd02", "second direct");
        calls[3] = call(address(timelockOne), address(0xA2), hex"aa02", "second gated");
        return DeclaredStatePlan({
            calls: calls,
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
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
        return DeclaredStatePlan({
            calls: calls,
            checks: planned.checks,
            expectations: planned.expectations,
            expectationDescriptions: planned.expectationDescriptions
        });
    }

    function mixedBatch(DeclaredStatePlan memory planned) internal view returns (TimelockBatch memory) {
        return this.externalTimelockBatch(address(timelockOne), onlyGatedBy(planned, address(timelockOne)));
    }

    function noBatch() internal pure returns (TimelockBatch memory) {
        TimelockBatch memory batch;
        return batch;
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

    function registryData(bytes32 head) internal pure returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: NAMESPACE, migration: head});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, keccak256(abi.encode(STATE_HASH, head)), prerequisites, "")
        );
    }

    function testTimelockBatchPutsGuardFirstThenCallsInPlanOrderThenTheRecord() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        assertEq(batch.timelock, address(timelockOne));
        assertEq(batch.targets.length, 4);
        assertEq(batch.values.length, 4);
        assertEq(batch.payloads.length, 4);
        assertEq(batch.descriptions.length, 4);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(batch.descriptions[0], "pre-state guard");
        assertEq(batch.targets[1], address(0xA1));
        assertEq(batch.payloads[1], hex"aa01");
        assertEq(batch.descriptions[1], "first gated");
        assertEq(batch.targets[2], address(0xA2));
        assertEq(batch.payloads[2], hex"aa02");
        assertEq(batch.descriptions[2], "second gated");
        assertEq(batch.targets[3], address(registry));
        assertEq(batch.payloads[3], registryData(MIGRATION_HEAD_GENESIS));
        assertEq(batch.descriptions[3], "migration registry record");
        for (uint256 i = 0; i < 4; i++) {
            assertEq(batch.values[i], 0);
        }
    }

    function testTimelockBatchSaltIsTheRecordAtTheLineHead() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        assertEq(batch.salt, keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS)));
    }

    function testTimelockBatchSaltForOneStateHashDiffersOnceTheLineHeadHasMoved(bytes32 landed) external {
        vm.assume(landed != bytes32(0) && landed != MIGRATION_HEAD_GENESIS);
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch memory before = this.externalTimelockBatch(address(timelockOne), planned);

        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: NAMESPACE, migration: MIGRATION_HEAD_GENESIS
        });
        vm.prank(root);
        registry.applyMigrationV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, landed, prerequisites, "");

        TimelockBatch memory moved = this.externalTimelockBatch(address(timelockOne), planned);
        assertEq(moved.salt, keccak256(abi.encode(STATE_HASH, landed)));
        assertNotEq(moved.salt, before.salt);
    }

    function testTimelockBatchIdIsTheTimelocksOwnBatchHash() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));
        assertEq(
            batch.id,
            timelockOne.hashOperationBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
        );
    }

    function testTimelockBatchIdTracksTheGuardChecks() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        bytes32 before = this.externalTimelockBatch(address(timelockOne), planned).id;
        planned.checks[1].expectedResultHash = keccak256("drifted");
        assertTrue(this.externalTimelockBatch(address(timelockOne), planned).id != before);
    }

    function testTimelockBatchNoCallsIsGuardAndRecordOnly() external view {
        DeclaredStatePlan memory planned = DeclaredStatePlan({
            calls: new PlannedCall[](0),
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);
        assertEq(batch.targets.length, 2);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.targets[1], address(registry));
        assertEq(batch.payloads[1], registryData(MIGRATION_HEAD_GENESIS));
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

    function testTimelockBatchKeepsUntaggedCallsInPlanOrder() external view {
        PlannedCall[] memory calls = new PlannedCall[](4);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "first untagged");
        calls[1] = call(address(timelockOne), address(0xA1), hex"aa01", "first gated");
        calls[2] = call(address(0), address(0xD2), hex"dd02", "second untagged");
        calls[3] = call(address(timelockOne), address(0xA2), hex"aa02", "second gated");
        DeclaredStatePlan memory planned = DeclaredStatePlan({
            calls: calls,
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });

        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        assertEq(batch.targets.length, 6);
        assertEq(batch.payloads.length, 6);
        assertEq(batch.values.length, 6);
        assertEq(batch.descriptions.length, 6);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(batch.targets[1], address(0xD1));
        assertEq(batch.payloads[1], hex"dd01");
        assertEq(batch.descriptions[1], "first untagged");
        assertEq(batch.targets[2], address(0xA1));
        assertEq(batch.payloads[2], hex"aa01");
        assertEq(batch.descriptions[2], "first gated");
        assertEq(batch.targets[3], address(0xD2));
        assertEq(batch.payloads[3], hex"dd02");
        assertEq(batch.descriptions[3], "second untagged");
        assertEq(batch.targets[4], address(0xA2));
        assertEq(batch.payloads[4], hex"aa02");
        assertEq(batch.descriptions[4], "second gated");
        assertEq(batch.targets[5], address(registry));
        assertEq(batch.payloads[5], registryData(MIGRATION_HEAD_GENESIS));
        assertEq(batch.descriptions[5], "migration registry record");
        assertEq(
            batch.id,
            timelockOne.hashOperationBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
        );
    }

    function testSoleTimelockIsZeroForADirectOnlyPlan() external view {
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "first direct");
        calls[1] = call(address(0), address(0xD2), hex"dd02", "second direct");
        assertEq(
            this.externalSoleTimelock(
                DeclaredStatePlan({
                    calls: calls,
                    checks: checks(),
                    expectations: new PreStateCheck[](0),
                    expectationDescriptions: new string[](0)
                })
            ),
            address(0)
        );
    }

    function testSoleTimelockIsTheOneGatingTheCalls() external view {
        assertEq(this.externalSoleTimelock(mixedPlan()), address(timelockOne));
    }

    function testSoleTimelockRefusesAPlanSpanningTwoTimelocks() external {
        DeclaredStatePlan memory planned = mixedPlan();
        planned.calls[3].timelock = address(timelockTwo);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.PlanSpansTwoTimelocks.selector, address(timelockOne), address(timelockTwo)
            )
        );
        this.externalSoleTimelock(planned);
    }

    function testBuildOrdersGuardDirectCallsThenScheduleAndHoldsNoRecord() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch memory batch = mixedBatch(planned);

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);

        assertEq(bundle.txs.length, 4);
        assertEq(bundle.descriptions.length, 4);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], address(0xD1), hex"dd01");
        assertEq(bundle.descriptions[1], "first direct");
        assertTx(bundle.txs[2], address(0xD2), hex"dd02");
        assertEq(bundle.descriptions[2], "second direct");
        assertTx(bundle.txs[3], address(timelockOne), scheduleData(batch, DELAY_ONE));
        assertEq(batch.targets[batch.targets.length - 1], address(registry));
        assertEq(batch.payloads[batch.payloads.length - 1], registryData(MIGRATION_HEAD_GENESIS));
    }

    function testBuildScheduleDescriptionNamesOperationAndTimelock() external view {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);

        assertEq(bundle.txs.length, 2);
        string memory timelockName = vm.toString(address(timelockOne));
        assertEq(
            bundle.descriptions[1],
            string.concat(
                "schedule operation ",
                vm.toString(batch.id),
                " on timelock ",
                timelockName,
                ": pre-state guard; first gated; second gated; migration registry record"
            )
        );
    }

    function testBuildScheduleUsesTheLiveMinDelay() external {
        DeclaredStatePlan memory planned = gatedPlan(address(timelockOne));
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);
        vm.prank(address(timelockOne));
        timelockOne.updateDelay(5 days);

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);
        assertTx(bundle.txs[1], address(timelockOne), scheduleData(batch, 5 days));
    }

    function testBuildScheduleFromProposerSchedulesTheBatchId() external {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch memory batch = mixedBatch(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);

        vm.prank(root);
        (bool success, bytes memory reason) = bundle.txs[3].to.call(bundle.txs[3].data);
        assertEq(reason, "");
        assertTrue(success);
        assertTrue(timelockOne.isOperationPending(batch.id));
        assertEq(timelockOne.getTimestamp(batch.id), block.timestamp + DELAY_ONE);
    }

    function testBuildDirectOnlyHasNoTimelockTxs() external view {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "direct");
        DeclaredStatePlan memory planned = DeclaredStatePlan({
            calls: calls,
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
        DeclaredStateBundle memory bundle = this.externalBuild(planned, noBatch());
        assertEq(bundle.txs.length, 3);
        assertTx(bundle.txs[1], address(0xD1), hex"dd01");
        assertTx(bundle.txs[2], address(registry), registryData(MIGRATION_HEAD_GENESIS));
        assertEq(bundle.batch.timelock, address(0));
    }

    function testBuildCarriesTheBatch() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch memory batch = mixedBatch(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);
        assertEq(bundle.batch.timelock, address(timelockOne));
        assertEq(bundle.batch.salt, batch.salt);
        assertEq(bundle.batch.id, batch.id);
    }

    function testBuildRefusesCallGatedByAnotherTimelock() external {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch memory batch = mixedBatch(planned);
        planned.calls[3].timelock = address(timelockTwo);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.TimelockedCallWithoutBatch.selector,
                3,
                address(timelockTwo),
                address(0xA2),
                hex"aa02"
            )
        );
        this.externalBuild(planned, batch);
    }

    function testBuildRefusesTimelockedCallWithoutBatch() external {
        DeclaredStatePlan memory planned = mixedPlan();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.TimelockedCallWithoutBatch.selector,
                1,
                address(timelockOne),
                address(0xA1),
                hex"aa01"
            )
        );
        this.externalBuild(planned, noBatch());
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
                "\",\"descriptions\":[\"pre-state guard\",\"quote \\\" backslash \\\\\",\"second gated\",\"migration registry record\"]}"
            )
        );
        assertEq(vm.parseJsonUint(json, ".chainId"), block.chainid);
        assertEq(vm.parseJsonAddress(json, ".to"), address(timelockOne));
        assertEq(vm.parseJsonString(json, ".value"), "0");
        assertEq(vm.parseJsonBytes32(json, ".operationId"), batch.id);
        assertEq(vm.parseJsonBytes(json, ".data"), LibDeclaredStateBundle.executeCalldata(batch));
        string[] memory descriptions = vm.parseJsonStringArray(json, ".descriptions");
        assertEq(descriptions.length, 4);
        assertEq(descriptions[1], planned.calls[0].description);
    }

    function testRecordJsonHoldsTheOneOperation() external view {
        DeclaredStatePlan memory planned = mixedPlan();
        TimelockBatch memory batch = mixedBatch(planned);
        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, keccak256("bundle hash"), 7);
        assertEq(vm.parseJsonAddress(json, ".operation.timelock"), batch.timelock);
        assertEq(vm.parseJsonBytes32(json, ".operation.salt"), batch.salt);
        assertEq(vm.parseJsonBytes32(json, ".operation.operationId"), batch.id);
        assertEq(vm.parseJsonKeys(json, ".operation").length, 3);
        assertFalse(vm.keyExistsJson(json, ".operations"));
        assertEq(vm.parseJsonStringArray(json, ".descriptions").length, bundle.descriptions.length);
    }

    function testRecordJsonNoOperationIsNull() external view {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(address(0), address(0xD1), hex"dd01", "direct");
        DeclaredStatePlan memory planned = DeclaredStatePlan({
            calls: calls,
            checks: checks(),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
        DeclaredStateBundle memory bundle = this.externalBuild(planned, noBatch());
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, bytes32(0), 0);
        assertTrue(vm.contains(json, "\"operation\":null,"));
        assertFalse(vm.keyExistsJson(json, ".operations"));
    }

    function expectations() internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory list = new PreStateCheck[](2);
        list[0] =
            PreStateCheck({target: address(0xE1), data: hex"ee01", expectedResultHash: keccak256("first expected")});
        list[1] =
            PreStateCheck({target: address(0xE2), data: hex"ee02", expectedResultHash: keccak256("second expected")});
        return list;
    }

    function expecting(DeclaredStatePlan memory planned) internal pure returns (DeclaredStatePlan memory) {
        planned.expectations = expectations();
        planned.expectationDescriptions = new string[](2);
        planned.expectationDescriptions[0] = "first read answers 0x01";
        planned.expectationDescriptions[1] = "second read answers 0x02";
        return planned;
    }

    function testTimelockBatchPutsTheExpectationsCallAfterEveryCallAndBeforeTheRecord() external view {
        TimelockBatch memory batch =
            this.externalTimelockBatch(address(timelockOne), expecting(gatedPlan(address(timelockOne))));

        assertEq(batch.targets.length, 5);
        assertEq(batch.values.length, 5);
        assertEq(batch.payloads.length, 5);
        assertEq(batch.descriptions.length, 5);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (checks())));
        assertEq(batch.descriptions[0], "pre-state guard");
        assertEq(batch.targets[1], address(0xA1));
        assertEq(batch.payloads[1], hex"aa01");
        assertEq(batch.descriptions[1], "first gated");
        assertEq(batch.targets[2], address(0xA2));
        assertEq(batch.payloads[2], hex"aa02");
        assertEq(batch.descriptions[2], "second gated");
        assertEq(batch.targets[3], CHECKER);
        assertEq(batch.payloads[3], abi.encodeCall(IPreStateChecker.check, (expectations())));
        assertEq(batch.descriptions[3], "expectations: first read answers 0x01; second read answers 0x02");
        assertEq(batch.targets[4], address(registry));
        assertEq(batch.payloads[4], registryData(MIGRATION_HEAD_GENESIS));
        assertEq(batch.descriptions[4], "migration registry record");
        for (uint256 i = 0; i < 5; i++) {
            assertEq(batch.values[i], 0);
        }
    }

    function testTimelockBatchNoCallsWithExpectationsIsGuardThenExpectationsCallThenRecord() external view {
        DeclaredStatePlan memory planned = expecting(gatedPlan(address(timelockOne)));
        planned.calls = new PlannedCall[](0);
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), planned);

        assertEq(batch.targets.length, 3);
        assertEq(batch.targets[0], CHECKER);
        assertEq(batch.payloads[0], abi.encodeCall(IPreStateChecker.check, (checks())));
        assertEq(batch.targets[1], CHECKER);
        assertEq(batch.payloads[1], abi.encodeCall(IPreStateChecker.check, (expectations())));
        assertEq(batch.descriptions[1], "expectations: first read answers 0x01; second read answers 0x02");
        assertEq(batch.targets[2], address(registry));
        assertEq(batch.payloads[2], registryData(MIGRATION_HEAD_GENESIS));
    }

    function testTimelockBatchWithoutExpectationsKeepsItsId() external view {
        TimelockBatch memory batch = this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne)));

        address[] memory targets = new address[](4);
        targets[0] = CHECKER;
        targets[1] = address(0xA1);
        targets[2] = address(0xA2);
        targets[3] = address(registry);
        bytes[] memory payloads = new bytes[](4);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (checks()));
        payloads[1] = hex"aa01";
        payloads[2] = hex"aa02";
        payloads[3] = registryData(MIGRATION_HEAD_GENESIS);
        assertEq(
            batch.id,
            timelockOne.hashOperationBatch(
                targets,
                new uint256[](4),
                payloads,
                bytes32(0),
                keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS))
            )
        );
    }

    function testTimelockBatchIdTracksTheExpectations() external view {
        DeclaredStatePlan memory planned = expecting(gatedPlan(address(timelockOne)));
        bytes32 id = this.externalTimelockBatch(address(timelockOne), planned).id;

        address[] memory targets = new address[](5);
        targets[0] = CHECKER;
        targets[1] = address(0xA1);
        targets[2] = address(0xA2);
        targets[3] = CHECKER;
        targets[4] = address(registry);
        bytes[] memory payloads = new bytes[](5);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (checks()));
        payloads[1] = hex"aa01";
        payloads[2] = hex"aa02";
        payloads[3] = abi.encodeCall(IPreStateChecker.check, (expectations()));
        payloads[4] = registryData(MIGRATION_HEAD_GENESIS);
        assertEq(
            id,
            timelockOne.hashOperationBatch(
                targets,
                new uint256[](5),
                payloads,
                bytes32(0),
                keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS))
            )
        );
        assertNotEq(id, this.externalTimelockBatch(address(timelockOne), gatedPlan(address(timelockOne))).id);

        planned.expectations[1].expectedResultHash = keccak256("drifted");
        assertNotEq(this.externalTimelockBatch(address(timelockOne), planned).id, id);
    }

    function testBuildWithABatchHoldsNoExpectationsCallOutsideTheSchedule() external view {
        DeclaredStatePlan memory planned = expecting(mixedPlan());
        TimelockBatch memory batch = mixedBatch(planned);

        DeclaredStateBundle memory bundle = this.externalBuild(planned, batch);

        assertEq(batch.targets.length, 5);
        assertEq(batch.targets[3], CHECKER);
        assertEq(batch.payloads[3], abi.encodeCall(IPreStateChecker.check, (expectations())));
        assertEq(bundle.txs.length, 4);
        assertEq(bundle.descriptions.length, 4);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (checks())));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], address(0xD1), hex"dd01");
        assertEq(bundle.descriptions[1], "first direct");
        assertTx(bundle.txs[2], address(0xD2), hex"dd02");
        assertEq(bundle.descriptions[2], "second direct");
        assertTx(bundle.txs[3], address(timelockOne), scheduleData(batch, DELAY_ONE));
        assertEq(
            bundle.descriptions[3],
            string.concat(
                "schedule operation ",
                vm.toString(batch.id),
                " on timelock ",
                vm.toString(address(timelockOne)),
                ": pre-state guard; first gated; second gated; ",
                "expectations: first read answers 0x01; second read answers 0x02; migration registry record"
            )
        );
    }
}
