// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {MigrationRegistry} from "../../../src/concrete/MigrationRegistry.sol";
import {DeclaredStatePlan} from "../../../src/lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/lib/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";

contract LibDeclaredStateBundleTest is Test {
    address constant CHECKER = address(0xC0FFEE);
    bytes32 constant NAMESPACE = keccak256("declared-state-bundle-test");
    bytes32 constant STATE_HASH = keccak256("expected state");
    uint256 constant PINNED_BLOCK = 12345;

    IMigrationRegistryV5 internal registry;
    address internal root;

    function setUp() public {
        registry = IMigrationRegistryV5(LibRainDeploy.etchAndDeployZoltu(vm, type(MigrationRegistry).creationCode));
        root = makeAddr("root");
    }

    function externalBuild(DeclaredStatePlan memory planned) external view returns (DeclaredStateBundle memory) {
        return LibDeclaredStateBundle.build(planned, CHECKER, root, NAMESPACE, STATE_HASH, PINNED_BLOCK);
    }

    function externalRequireAuthorised(SafeTx[] memory txs) external {
        LibDeclaredStateBundle.requireAuthorised(vm, root, txs);
    }

    function plannedCall(address target, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            ordering: CallOrdering.Init, timelock: address(0), target: target, data: data, description: description
        });
    }

    function twoCallPlan() internal pure returns (DeclaredStatePlan memory) {
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = plannedCall(address(0xA1), hex"aa01", "first call");
        calls[1] = plannedCall(address(0xA2), hex"aa02", "second call");
        PreStateCheck[] memory checks = new PreStateCheck[](2);
        checks[0] = PreStateCheck({target: address(0xB1), data: hex"bb01", expectedResultHash: keccak256("one")});
        checks[1] = PreStateCheck({target: address(0xB2), data: hex"bb02", expectedResultHash: keccak256("two")});
        return DeclaredStatePlan({calls: calls, checks: checks});
    }

    function expectedRegistryData(bytes32 head) internal view returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: root, namespace: NAMESPACE, migration: head});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (
                root,
                NAMESPACE,
                keccak256(abi.encode(STATE_HASH, PINNED_BLOCK)),
                prerequisites,
                abi.encode(STATE_HASH, PINNED_BLOCK)
            )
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

    function testBuildRecordsMigrationIdStateHashAndPinnedBlock() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.expectedStateHash, STATE_HASH);
        assertEq(bundle.pinnedBlock, PINNED_BLOCK);
        assertEq(bundle.migration, keccak256(abi.encode(STATE_HASH, PINNED_BLOCK)));
    }

    function testBuildRegistryRecordTargetsDeployedRegistry() external view {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.txs[3].to, LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
    }

    function testBuildPrerequisiteIsLiveLineHead() external {
        bytes32 prior = keccak256("prior migration");
        Prerequisite[] memory genesis = new Prerequisite[](1);
        genesis[0] = Prerequisite({writer: root, namespace: NAMESPACE, migration: MIGRATION_HEAD_GENESIS});
        vm.prank(root);
        registry.applyMigrationV5(root, NAMESPACE, prior, genesis, "");
        assertEq(registry.headV5(root, NAMESPACE), prior);

        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        assertEq(bundle.txs[3].data, expectedRegistryData(prior));
    }

    function testBuildRegistryRecordAppliesFromRoot() external {
        DeclaredStateBundle memory bundle = this.externalBuild(twoCallPlan());
        vm.prank(root);
        (bool success, bytes memory reason) = bundle.txs[3].to.call(bundle.txs[3].data);
        assertEq(reason, "");
        assertTrue(success);
        bytes32 migration = keccak256(abi.encode(STATE_HASH, PINNED_BLOCK));
        assertEq(registry.headV5(root, NAMESPACE), migration);
        assertEq(registry.appliedV5(root, NAMESPACE, migration), block.timestamp);
        assertEq(registry.appliedByV5(root, NAMESPACE, migration), root);
    }

    function testBuildNoCallsIsGuardAndRegistryRecordOnly() external view {
        DeclaredStatePlan memory planned =
            DeclaredStatePlan({calls: new PlannedCall[](0), checks: new PreStateCheck[](0)});
        DeclaredStateBundle memory bundle = this.externalBuild(planned);
        assertEq(bundle.txs.length, 2);
        assertTx(bundle.txs[0], CHECKER, abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        assertTx(bundle.txs[1], address(registry), expectedRegistryData(MIGRATION_HEAD_GENESIS));
    }

    function testBuildNonZeroTimelockRevertsWithIndexTargetAndData(address timelock) external {
        vm.assume(timelock != address(0));
        DeclaredStatePlan memory planned = twoCallPlan();
        planned.calls[1].timelock = timelock;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.TimelockedCallUnsupported.selector, 1, address(0xA2), hex"aa02"
            )
        );
        this.externalBuild(planned);
    }

    function testRequireAuthorisedRejectsWithIndexAndReason() external {
        MockCallRecorder recorder = new MockCallRecorder();
        address other = makeAddr("other");
        MockOwnable owned = new MockOwnable(other);
        SafeTx[] memory txs = new SafeTx[](2);
        txs[0] = SafeTx({to: address(recorder), value: 0, data: "first", operation: Enum.Operation.Call});
        bytes memory data = abi.encodeCall(Ownable.transferOwnership, (root));
        txs[1] = SafeTx({to: address(owned), value: 0, data: data, operation: Enum.Operation.Call});

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.CallNotAuthorisedByRootSafe.selector,
                1,
                address(owned),
                data,
                abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, root)
            )
        );
        this.externalRequireAuthorised(txs);
        assertEq(recorder.callCount(), 0);
        assertEq(owned.owner(), other);
    }

    function testRequireAuthorisedCallsFromRootAndLeavesStateUnchanged() external {
        MockCallRecorder recorder = new MockCallRecorder();
        MockOwnable owned = new MockOwnable(root);
        address next = makeAddr("next");
        SafeTx[] memory txs = new SafeTx[](2);
        txs[0] = SafeTx({to: address(recorder), value: 0, data: "first", operation: Enum.Operation.Call});
        txs[1] = SafeTx({
            to: address(owned),
            value: 0,
            data: abi.encodeCall(Ownable.transferOwnership, (next)),
            operation: Enum.Operation.Call
        });

        vm.expectCall(address(owned), abi.encodeCall(Ownable.transferOwnership, (next)));
        this.externalRequireAuthorised(txs);
        assertEq(recorder.callCount(), 0);
        assertEq(owned.owner(), root);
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
                vm.toString(keccak256(abi.encode(STATE_HASH, PINNED_BLOCK))),
                "\",\"descriptions\":[\"pre-state guard\",\"quote \\\" backslash \\\\ newline \\n\",",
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
}
