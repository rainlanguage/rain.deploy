// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";

import {
    SafeQueueHashMismatch,
    SafeQueueMalformed,
    SafeQueueNonceMismatch
} from "../../../src/abstract/SafeQueueBundleScript.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {MigrationRegistry} from "../../../src/concrete/MigrationRegistry.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {ExampleDeclaredStateBundleScript} from "../../concrete/ExampleDeclaredStateBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibSafe} from "../../../src/lib/LibSafe.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {ExampleSafeQueueBundleScript} from "../../concrete/ExampleSafeQueueBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

struct QueueEntry {
    SafeTx txn;
    uint256 nonce;
    bytes32 safeTxHash;
}

/// @dev Each field holds its entries JSON-encoded as the Safe Transaction Service returns them.
struct QueueFile {
    string[] to;
    string[] value;
    string[] data;
    string[] operation;
    string[] nonce;
    string[] safeTxHash;
}

/// @dev `vm.setEnv` is process-wide, so `SAFE_QUEUE` is set by one test only.
contract SafeQueueBundleScriptTest is Test {
    string internal constant ARTIFACT_ROOT = "fixture-lib/safe-queue-bundle-script";
    uint256 internal constant FIELD_COUNT = 6;
    uint256 internal constant TRANSFER_VALUE = 1 ether;

    Safe internal sSafe;
    MockCallRecorder internal sRecorder;
    ExampleSafeQueueBundleScript internal sScript;
    uint256 internal sAtSetUp;

    /// A local Safe v1.4.1 with two owners and a threshold of two, on the
    /// canonical runtime code etched at the canonical addresses, that has
    /// already executed one transaction.
    function deploySafe() internal returns (Safe) {
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, LibSafe.SAFE_V1_4_1_L2_SINGLETON_RUNTIME_CODE);
        vm.etch(LibSafe.SAFE_V1_4_1_PROXY_FACTORY, LibSafe.SAFE_V1_4_1_PROXY_FACTORY_RUNTIME_CODE);
        vm.etch(LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY, LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY_RUNTIME_CODE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        Safe safe = LibForkSafe.deploy(owners, 2);
        LibSafeFork.execute(
            vm, safe, SafeTx({to: makeAddr("prior"), value: 0, data: "", operation: Enum.Operation.Call})
        );
        return safe;
    }

    function artifactPath(string memory name) internal returns (string memory) {
        vm.createDir(ARTIFACT_ROOT, true);
        return string.concat(ARTIFACT_ROOT, "/", name, ".json");
    }

    function testQueueSafeIsTheScriptSafe() external {
        Safe safe = Safe(payable(makeAddr("safe")));
        ExampleSafeQueueBundleScript script =
            new ExampleSafeQueueBundleScript(safe, new MockCallRecorder(), artifactPath("queue-safe"));
        assertEq(script.queueSafe(), address(safe));
    }

    function testSetUpExecutesTheSafeQueue() external {
        assertFalse(vm.envExists("SAFE_QUEUE"), "SAFE_QUEUE unset before the test");
        sSafe = deploySafe();
        assertGt(sSafe.nonce(), 0, "Safe has executed");
        sRecorder = new MockCallRecorder();
        sScript = new ExampleSafeQueueBundleScript(sSafe, sRecorder, artifactPath("bundle"));
        sAtSetUp = vm.snapshotState();

        checkNoQueueExecutesNothing();
        checkOneTxQueueExecutes();
        checkTwoTxQueueExecutesInOrder();
        checkMismatchedLengthsRevert();
        checkNonceMismatchReverts();
        checkHashMismatchReverts();
        checkRunAuthorsOnTheQueue();
        checkDeclaredStateRunAuthorsOnTheQueue();

        vm.setEnv("SAFE_QUEUE", "");
    }

    function checkNoQueueExecutesNothing() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();

        sScript.setUp();
        assertEq(sSafe.nonce(), live, "unset: nonce");

        vm.setEnv("SAFE_QUEUE", "");
        sScript.setUp();
        assertEq(sSafe.nonce(), live, "empty: nonce");

        string memory missing = artifactPath("queue-missing");
        if (vm.exists(missing)) vm.removeFile(missing);
        vm.setEnv("SAFE_QUEUE", missing);
        sScript.setUp();
        assertEq(sSafe.nonce(), live, "missing file: nonce");

        vm.setEnv("SAFE_QUEUE", writeQueue("no-entries", queueFile(new QueueEntry[](0))));
        sScript.setUp();
        assertEq(sSafe.nonce(), live, "no entries: nonce");
        assertEq(sRecorder.callCount(), 0, "no calls");
    }

    function checkOneTxQueueExecutes() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();
        vm.deal(address(sSafe), TRANSFER_VALUE);
        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(transferTx(), live);

        vm.setEnv("SAFE_QUEUE", writeQueue("one-tx", queueFile(entries)));
        sScript.setUp();

        assertEq(sSafe.nonce(), live + 1, "one tx: nonce");
        assertEq(address(sRecorder).balance, TRANSFER_VALUE, "one tx: transferred");
        assertEq(sRecorder.callCount(), 1, "one tx: calls");
        assertEq(sRecorder.calls(0).caller, address(sSafe), "one tx: caller");
        assertEq(sRecorder.calls(0).value, TRANSFER_VALUE, "one tx: value");
        assertEq(sRecorder.calls(0).data, hex"c0ffee", "one tx: data");
    }

    function checkTwoTxQueueExecutesInOrder() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();

        vm.setEnv("SAFE_QUEUE", writeQueue("two-tx", queueFile(twoCalls(live))));
        sScript.setUp();

        assertEq(sSafe.nonce(), live + 2, "two tx: nonce");
        assertEq(sRecorder.callCount(), 2, "two tx: calls");
        assertEq(sRecorder.calls(0).data, bytes("first"), "first call");
        assertEq(sRecorder.calls(1).data, bytes("second"), "second call");
    }

    function checkMismatchedLengthsRevert() internal {
        for (uint256 field = 0; field < FIELD_COUNT; field++) {
            vm.revertToState(sAtSetUp);
            uint256 live = sSafe.nonce();
            vm.deal(address(sSafe), TRANSFER_VALUE);
            QueueEntry[] memory entries = new QueueEntry[](1);
            entries[0] = entry(transferTx(), live);
            QueueFile memory file = withExtraEntry(queueFile(entries), field);

            vm.setEnv("SAFE_QUEUE", writeQueue(string.concat("malformed-", vm.toString(field)), file));
            vm.expectRevert(abi.encodeWithSelector(SafeQueueMalformed.selector));
            sScript.setUp();
        }
    }

    function checkNonceMismatchReverts() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();
        QueueEntry[] memory entries = new QueueEntry[](1);

        entries[0] = entry(transferTx(), live + 1);
        expectNonceMismatch("nonce-ahead", entries, live, live + 1);

        entries[0] = entry(transferTx(), live - 1);
        expectNonceMismatch("nonce-behind", entries, live, live - 1);

        entries = new QueueEntry[](2);
        entries[0] = entry(transferTx(), live);
        entries[1] = entry(transferTx(), live + 2);
        expectNonceMismatch("nonce-gap", entries, live + 1, live + 2);
    }

    function expectNonceMismatch(string memory name, QueueEntry[] memory entries, uint256 expected, uint256 actual)
        internal
    {
        vm.revertToState(sAtSetUp);
        vm.deal(address(sSafe), 2 * TRANSFER_VALUE);
        vm.setEnv("SAFE_QUEUE", writeQueue(name, queueFile(entries)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueNonceMismatch.selector, expected, actual));
        sScript.setUp();
    }

    function checkHashMismatchReverts() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();
        QueueEntry[] memory entries = new QueueEntry[](1);
        string[4] memory fields = ["to", "value", "data", "operation"];
        for (uint256 field = 0; field < fields.length; field++) {
            QueueEntry memory signed = entry(transferTx(), live);
            entries[0] = QueueEntry({txn: tampered(signed.txn, field), nonce: live, safeTxHash: signed.safeTxHash});
            expectHashMismatch(
                string.concat("tampered-", fields[field]),
                entries,
                live,
                signed.safeTxHash,
                hashOf(entries[0].txn, live)
            );
        }

        bytes32 atNextNonce = hashOf(transferTx(), live + 1);
        entries[0] = QueueEntry({txn: transferTx(), nonce: live, safeTxHash: atNextNonce});
        expectHashMismatch("hash-at-next-nonce", entries, live, atNextNonce, hashOf(transferTx(), live));

        entries = twoCalls(live);
        bytes32 secondSigned = entries[1].safeTxHash;
        entries[1].txn = tampered(entries[1].txn, 2);
        expectHashMismatch("tampered-second", entries, live + 1, secondSigned, hashOf(entries[1].txn, live + 1));
    }

    function expectHashMismatch(
        string memory name,
        QueueEntry[] memory entries,
        uint256 nonce,
        bytes32 expected,
        bytes32 actual
    ) internal {
        vm.revertToState(sAtSetUp);
        vm.deal(address(sSafe), TRANSFER_VALUE + 1);
        vm.setEnv("SAFE_QUEUE", writeQueue(name, queueFile(entries)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueHashMismatch.selector, nonce, expected, actual));
        sScript.setUp();
    }

    /// `run()` refuses a state only the queue produces, and once `setUp()` has
    /// executed the queue it authors the bundle at the nonce after it.
    function checkRunAuthorsOnTheQueue() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();

        vm.expectRevert(abi.encodeWithSelector(ExampleSafeQueueBundleScript.QueuedCallMissing.selector, 0));
        sScript.run();

        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(callTx("queued"), live);
        vm.setEnv("SAFE_QUEUE", writeQueue("queued", queueFile(entries)));
        sScript.setUp();
        assertEq(sSafe.nonce(), live + 1, "queued tx executed");

        bytes32 authored = sScript.run();

        assertEq(authored, hashOf(sScript.bundleCall(sRecorder), live + 1), "authored at the next nonce");
        assertEq(sSafe.nonce(), live + 2, "bundle executed on top");
        assertEq(sRecorder.callCount(), 2, "queued then bundle");
        assertEq(sRecorder.calls(0).data, bytes("queued"), "queued call first");
        assertEq(sRecorder.calls(1).data, bytes("bundle"), "bundle call second");
    }

    /// A `DeclaredStateBundleScript` replays the queue on its root Safe, then
    /// authors at the nonce after it, its registry record on top of the
    /// migration the queue applied.
    function checkDeclaredStateRunAuthorsOnTheQueue() internal {
        vm.revertToState(sAtSetUp);
        uint256 live = sSafe.nonce();
        IMigrationRegistryV5 registry =
            IMigrationRegistryV5(LibRainDeploy.etchAndDeployZoltu(vm, type(MigrationRegistry).creationCode));
        ExampleDeclaredStateBundleScript script = new ExampleDeclaredStateBundleScript(sSafe);
        bytes32 namespace = script.NAMESPACE();
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        registry.approveV5(namespace, address(sSafe));
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, type(PreStateChecker).creationCode);
        }
        assertEq(
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.codehash,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH,
            "declared: checker"
        );
        MockOwnable owned = new MockOwnable(address(sSafe));
        Resource[] memory resources = new Resource[](2);
        resources[0] = new OwnerResourceKind()
            .resource("vault", OwnerDeclaration({target: address(owned), owner: makeAddr("next")}));
        resources[1] = new MockPlannedCallsResourceKind().declaringSafe("root safe", address(sSafe));
        script.setResources(resources);
        vm.createDir(script.BUNDLE_DIR(), true);
        bytes32 queuedMigration = keccak256("queued migration");
        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(
            SafeTx({
                to: address(registry),
                value: 0,
                data: applyMigrationData(script.NAMESPACE(), queuedMigration, MIGRATION_HEAD_GENESIS),
                operation: Enum.Operation.Call
            }),
            live
        );

        vm.setEnv("SAFE_QUEUE", writeQueue("declared-state", queueFile(entries)));
        script.setUp();
        assertEq(sSafe.nonce(), live + 1, "declared: queued tx executed");
        assertEq(
            registry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, script.NAMESPACE()),
            queuedMigration,
            "declared: queued head"
        );

        SafeTx[] memory txs = script.bundle();
        bytes32 migration = declaredMigration(resources, queuedMigration);
        assertEq(txs.length, 3, "declared: bundle length");
        assertEq(txs[0].to, LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS, "declared: guard");
        assertEq(
            txs[2].data,
            applyMigrationData(script.NAMESPACE(), migration, queuedMigration),
            "declared: registry record on the queued head"
        );

        assertEq(script.run(), LibSafeTx.bundleSafeTxHash(sSafe, txs, live + 1), "declared: authored at the next nonce");
        assertEq(sSafe.nonce(), live + 2, "declared: bundle executed on top");
        assertEq(owned.owner(), makeAddr("next"), "declared: owner");
        assertEq(registry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, script.NAMESPACE()), migration, "declared: head");
    }

    function applyMigrationData(bytes32 namespace, bytes32 migration, bytes32 head)
        internal
        pure
        returns (bytes memory)
    {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: LibRegistryAuthority.ROOT_AUTHORITY, namespace: namespace, migration: head});
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (LibRegistryAuthority.ROOT_AUTHORITY, namespace, migration, prerequisites, "")
        );
    }

    function declaredMigration(Resource[] memory resources, bytes32 head) internal view returns (bytes32) {
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: address(sSafe), resources: resources, dataSources: new DataSource[](0)
        });
        return keccak256(abi.encode(keccak256(bytes(LibDeclaredState.expectedStateJson(state))), head));
    }

    function transferTx() internal view returns (SafeTx memory) {
        return
            SafeTx({to: address(sRecorder), value: TRANSFER_VALUE, data: hex"c0ffee", operation: Enum.Operation.Call});
    }

    function callTx(bytes memory data) internal view returns (SafeTx memory) {
        return SafeTx({to: address(sRecorder), value: 0, data: data, operation: Enum.Operation.Call});
    }

    function twoCalls(uint256 live) internal view returns (QueueEntry[] memory) {
        QueueEntry[] memory entries = new QueueEntry[](2);
        entries[0] = entry(callTx("first"), live);
        entries[1] = entry(callTx("second"), live + 1);
        return entries;
    }

    function tampered(SafeTx memory txn, uint256 field) internal pure returns (SafeTx memory) {
        SafeTx memory changed = SafeTx({to: txn.to, value: txn.value, data: txn.data, operation: txn.operation});
        if (field == 0) changed.to = address(0xdead);
        if (field == 1) changed.value = txn.value + 1;
        if (field == 2) changed.data = bytes.concat(txn.data, hex"00");
        if (field == 3) changed.operation = Enum.Operation.DelegateCall;
        return changed;
    }

    function hashOf(SafeTx memory txn, uint256 nonce) internal view returns (bytes32) {
        return
            sSafe.getTransactionHash(txn.to, txn.value, txn.data, txn.operation, 0, 0, 0, address(0), address(0), nonce);
    }

    function entry(SafeTx memory txn, uint256 nonce) internal view returns (QueueEntry memory) {
        return QueueEntry({txn: txn, nonce: nonce, safeTxHash: hashOf(txn, nonce)});
    }

    function quoted(string memory raw) internal pure returns (string memory) {
        return string.concat("\"", raw, "\"");
    }

    function queueFile(QueueEntry[] memory entries) internal pure returns (QueueFile memory) {
        QueueFile memory file = QueueFile({
            to: new string[](entries.length),
            value: new string[](entries.length),
            data: new string[](entries.length),
            operation: new string[](entries.length),
            nonce: new string[](entries.length),
            safeTxHash: new string[](entries.length)
        });
        for (uint256 i = 0; i < entries.length; i++) {
            file.to[i] = quoted(vm.toString(entries[i].txn.to));
            file.value[i] = quoted(vm.toString(entries[i].txn.value));
            file.data[i] = quoted(vm.toString(entries[i].txn.data));
            file.operation[i] = vm.toString(uint256(entries[i].txn.operation));
            file.nonce[i] = vm.toString(entries[i].nonce);
            file.safeTxHash[i] = quoted(vm.toString(entries[i].safeTxHash));
        }
        return file;
    }

    function withExtra(string[] memory items) internal pure returns (string[] memory) {
        string[] memory longer = new string[](items.length + 1);
        for (uint256 i = 0; i < items.length; i++) {
            longer[i] = items[i];
        }
        longer[items.length] = items[0];
        return longer;
    }

    function withExtraEntry(QueueFile memory file, uint256 field) internal pure returns (QueueFile memory) {
        if (field == 0) file.to = withExtra(file.to);
        if (field == 1) file.value = withExtra(file.value);
        if (field == 2) file.data = withExtra(file.data);
        if (field == 3) file.operation = withExtra(file.operation);
        if (field == 4) file.nonce = withExtra(file.nonce);
        if (field == 5) file.safeTxHash = withExtra(file.safeTxHash);
        return file;
    }

    function jsonArray(string[] memory items) internal pure returns (string memory) {
        string memory json = "[";
        for (uint256 i = 0; i < items.length; i++) {
            if (i > 0) json = string.concat(json, ",");
            json = string.concat(json, items[i]);
        }
        return string.concat(json, "]");
    }

    function writeQueue(string memory name, QueueFile memory file) internal returns (string memory) {
        string memory path = artifactPath(string.concat("queue-", name));
        vm.writeFile(
            path,
            string.concat(
                "{\"to\":",
                jsonArray(file.to),
                ",\"value\":",
                jsonArray(file.value),
                ",\"data\":",
                jsonArray(file.data),
                ",\"operation\":",
                jsonArray(file.operation),
                ",\"nonce\":",
                jsonArray(file.nonce),
                ",\"safeTxHash\":",
                jsonArray(file.safeTxHash),
                "}"
            )
        );
        return path;
    }
}
