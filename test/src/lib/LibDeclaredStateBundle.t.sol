// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";

contract LibDeclaredStateBundleTest is Test {
    address constant CHECKER = address(0xC0FFEE);
    bytes32 constant NAMESPACE = keccak256("declared-state-bundle-test");
    bytes32 constant STATE_HASH = keccak256("expected state");
    uint256 constant PINNED_BLOCK = 12345;

    IMigrationRegistryV5 internal registry;
    address internal root;

    function setUp() public {
        registry = IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
        root = makeAddr("root");
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        registry.approveV5(NAMESPACE, root);
    }

    function externalBuild(DeclaredStatePlan memory planned) external view returns (DeclaredStateBundle memory) {
        TimelockBatch memory noBatch;
        return LibDeclaredStateBundle.build(planned, CHECKER, root, NAMESPACE, STATE_HASH, PINNED_BLOCK, noBatch);
    }

    function plannedCall(address target, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: address(0),
            target: target,
            data: data,
            description: description,
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
    }

    function twoCallPlan() internal pure returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = plannedCall(address(0xA1), hex"aa01", "first call");
        calls[1] = plannedCall(address(0xA2), hex"aa02", "second call");
        PreStateCheck[] memory checks = new PreStateCheck[](2);
        checks[0] = PreStateCheck({target: address(0xB1), data: hex"bb01", expectedResultHash: keccak256("one")});
        checks[1] = PreStateCheck({target: address(0xB2), data: hex"bb02", expectedResultHash: keccak256("two")});
        return DeclaredStatePlan({
            calls: calls, checks: checks, expectations: new PreStateCheck[](0), expectationDescriptions: new string[](0)
        });
    }

    function expectedRegistryData(bytes32 head) internal pure returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: NAMESPACE, migration: head});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, keccak256(abi.encode(STATE_HASH, head)), prerequisites, "")
        );
    }

    function assertTx(SafeTx memory txn, address to, bytes memory data) internal pure {
        assertEq(txn.to, to);
        assertEq(txn.value, 0);
        assertEq(txn.data, data);
        assertEq(uint8(txn.operation), uint8(Enum.Operation.Call));
    }

    function testBuildOrdersGuardThenCallsThenRegistryRecord() external view {
        DeclaredStatePlan memory planned = twoCallPlan();
        DeclaredStateBundle memory bundle = this.externalBuild(planned);

        assertEq(bundle.txs.length, 4);
        assertEq(bundle.descriptions.length, 4);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], address(0xA1), hex"aa01");
        assertEq(bundle.descriptions[1], "first call");
        assertTx(bundle.txs[2], address(0xA2), hex"aa02");
        assertEq(bundle.descriptions[2], "second call");
        assertTx(bundle.txs[3], address(registry), expectedRegistryData(MIGRATION_HEAD_GENESIS));
        assertEq(bundle.descriptions[3], "migration registry record");
    }

    function testBuildRecordsMigrationIdOfStateHashAndLineHeadAndThePinnedBlock() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.expectedStateHash, STATE_HASH);
        assertEq(bundle.pinnedBlock, PINNED_BLOCK);
        assertEq(bundle.migration, keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS)));
    }

    function testBuildRegistryRecordTargetsDeployedRegistry() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.txs[3].to, LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
    }

    function testBuildPrerequisiteIsLiveLineHead() external {
        bytes32 prior = keccak256("prior migration");
        Prerequisite[] memory genesis = new Prerequisite[](1);
        genesis[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: NAMESPACE, migration: MIGRATION_HEAD_GENESIS
        });
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        registry.applyMigrationV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, prior, genesis, "");
        assertEq(registry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE), prior);

        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.txs[3].data, expectedRegistryData(prior));
    }

    function testBuildRegistryRecordAppliesFromRootSafeOnRootLine() external {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        vm.prank(root);
        (bool success, bytes memory reason) = bundle.txs[3].to.call(bundle.txs[3].data);
        assertEq(reason, "");
        assertTrue(success);
        bytes32 migration = keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS));
        assertEq(registry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE), migration);
        assertEq(registry.appliedV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, migration), block.timestamp);
        assertEq(registry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, NAMESPACE, migration), root);
    }

    function testBuildNoCallsIsGuardAndRegistryRecordOnly() external view {
        DeclaredStatePlan memory planned = DeclaredStatePlan({
            calls: new PlannedCall[](0),
            checks: new PreStateCheck[](0),
            expectations: new PreStateCheck[](0),
            expectationDescriptions: new string[](0)
        });
        DeclaredStateBundle memory bundle = this.externalBuild(planned);
        assertEq(bundle.txs.length, 2);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertTx(bundle.txs[1], address(registry), expectedRegistryData(MIGRATION_HEAD_GENESIS));
    }

    function testRecordJsonShape() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        bundle.descriptions[1] = "quote \" backslash \\ newline \n";
        bytes32 hash = keccak256("bundle hash");
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, hash, 7);
        assertEq(
            json,
            string.concat(
                "{\"bundleHash\":\"",
                vm.toString(hash),
                "\",\"nonce\":7,\"pinnedBlock\":12345,\"expectedStateHash\":\"",
                vm.toString(STATE_HASH),
                "\",\"migration\":\"",
                vm.toString(keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS))),
                "\",\"operation\":null,\"descriptions\":[\"pre-state guard\",\"quote \\\" backslash \\\\ newline \\n\",",
                "\"second call\",\"migration registry record\"]}"
            )
        );
        assertEq(vm.parseJsonBytes32(json, ".bundleHash"), hash);
        assertEq(vm.parseJsonUint(json, ".nonce"), 7);
        assertEq(vm.parseJsonUint(json, ".pinnedBlock"), PINNED_BLOCK);
        assertEq(vm.parseJsonBytes32(json, ".expectedStateHash"), STATE_HASH);
        assertEq(vm.parseJsonBytes32(json, ".migration"), bundle.migration);
        string[] memory descriptions = vm.parseJsonStringArray(json, ".descriptions");
        assertEq(descriptions.length, 4);
        assertEq(descriptions[1], bundle.descriptions[1]);
    }

    function testRecordJsonNoDescriptions() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        bundle.descriptions = new string[](0);
        string memory json = LibDeclaredStateBundle.recordJson(vm, bundle, bytes32(0), 0);
        assertEq(vm.parseJsonStringArray(json, ".descriptions").length, 0);
    }

    function expectations() internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory list = new PreStateCheck[](2);
        list[0] =
            PreStateCheck({target: address(0xE1), data: hex"ee01", expectedResultHash: keccak256("first expected")});
        list[1] =
            PreStateCheck({target: address(0xE2), data: hex"ee02", expectedResultHash: keccak256("second expected")});
        return list;
    }

    function expectingPlan() internal pure returns (DeclaredStatePlan memory) {
        DeclaredStatePlan memory planned = twoCallPlan();
        planned.expectations = expectations();
        planned.expectationDescriptions = new string[](2);
        planned.expectationDescriptions[0] = "first read answers 0x01";
        planned.expectationDescriptions[1] = "second read answers 0x02";
        return planned;
    }

    function testBuildPutsTheExpectationsCallAfterTheDirectCallsAndBeforeTheRecord() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(expectingPlan());

        assertEq(bundle.txs.length, 5);
        assertEq(bundle.descriptions.length, 5);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (twoCallPlan().checks)));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], address(0xA1), hex"aa01");
        assertEq(bundle.descriptions[1], "first call");
        assertTx(bundle.txs[2], address(0xA2), hex"aa02");
        assertEq(bundle.descriptions[2], "second call");
        assertTx(bundle.txs[3], CHECKER, abi.encodeCall(IPreStateChecker.check, (expectations())));
        assertEq(bundle.descriptions[3], "expectations: first read answers 0x01; second read answers 0x02");
        assertTx(bundle.txs[4], address(registry), expectedRegistryData(MIGRATION_HEAD_GENESIS));
        assertEq(bundle.descriptions[4], "migration registry record");
        assertEq(bundle.migration, keccak256(abi.encode(STATE_HASH, MIGRATION_HEAD_GENESIS)));
    }

    function testBuildNoCallsWithExpectationsIsGuardThenExpectationsCallThenRecord() external view {
        DeclaredStatePlan memory planned = expectingPlan();
        planned.calls = new PlannedCall[](0);
        DeclaredStateBundle memory bundle = this.externalBuild(planned);

        assertEq(bundle.txs.length, 3);
        assertEq(bundle.descriptions.length, 3);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (twoCallPlan().checks)));
        assertEq(bundle.descriptions[0], "pre-state guard");
        assertTx(bundle.txs[1], CHECKER, abi.encodeCall(IPreStateChecker.check, (expectations())));
        assertEq(bundle.descriptions[1], "expectations: first read answers 0x01; second read answers 0x02");
        assertTx(bundle.txs[2], address(registry), expectedRegistryData(MIGRATION_HEAD_GENESIS));
        assertEq(bundle.descriptions[2], "migration registry record");
    }

    function testBuildWithoutExpectationsIsGuardCallsRecordOnly() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());

        SafeTx[] memory txs = new SafeTx[](4);
        txs[0] = SafeTx({
            to: CHECKER,
            value: 0,
            data: abi.encodeCall(IPreStateChecker.check, (twoCallPlan().checks)),
            operation: Enum.Operation.Call
        });
        txs[1] = SafeTx({to: address(0xA1), value: 0, data: hex"aa01", operation: Enum.Operation.Call});
        txs[2] = SafeTx({to: address(0xA2), value: 0, data: hex"aa02", operation: Enum.Operation.Call});
        txs[3] = SafeTx({
            to: address(registry),
            value: 0,
            data: expectedRegistryData(MIGRATION_HEAD_GENESIS),
            operation: Enum.Operation.Call
        });
        string[] memory descriptions = new string[](4);
        descriptions[0] = "pre-state guard";
        descriptions[1] = "first call";
        descriptions[2] = "second call";
        descriptions[3] = "migration registry record";
        assertEq(abi.encode(bundle.txs), abi.encode(txs));
        assertEq(bundle.descriptions, descriptions);
    }

    function testBuildExpectationsDescriptionNamesEveryExpectingResource() external view {
        DeclaredStatePlan memory planned = expectingPlan();
        planned.expectations = new PreStateCheck[](3);
        planned.expectationDescriptions = new string[](3);
        planned.expectationDescriptions[0] = "one answers 0x01";
        planned.expectationDescriptions[1] = "two answers 0x02";
        planned.expectationDescriptions[2] = "three answers 0x03";
        assertEq(
            this.externalBuild(planned).descriptions[3],
            "expectations: one answers 0x01; two answers 0x02; three answers 0x03"
        );

        planned.expectations = new PreStateCheck[](1);
        planned.expectationDescriptions = new string[](1);
        planned.expectationDescriptions[0] = "only answers 0x04";
        assertEq(this.externalBuild(planned).descriptions[3], "expectations: only answers 0x04");
    }
}
