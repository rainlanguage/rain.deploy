// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";

import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafe} from "../../../src/lib/LibSafe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleSafeBundleScript} from "../../concrete/ExampleSafeBundleScript.sol";
import {IrreversibleExampleSafeBundleScript} from "../../concrete/IrreversibleExampleSafeBundleScript.sol";
import {RecordingExampleSafeBundleScript} from "../../concrete/RecordingExampleSafeBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// @title SafeBundleScriptTest
/// The inherited `run()` and `verify()` of `SafeBundleScript`, driven through
/// `ExampleSafeBundleScript` against a real Safe v1.4.1 created on a Base fork.
contract SafeBundleScriptTest is Test {
    /// Every artifact this suite writes lives under its own root.
    string constant ARTIFACT_ROOT = "fixture-lib/safe-bundle-script";

    Safe internal sSafe;
    MockCallRecorder internal sRecorder;
    ExampleSafeBundleScript internal sScript;
    string internal sPath;

    /// A fork Safe with two owners and a threshold of two, a recorder, and
    /// `name`'s own artifact path with no artifact at it, so only what this
    /// test writes can be read back.
    /// @param name The artifact's file name.
    function setUpFork(string memory name) internal {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        sRecorder = new MockCallRecorder();
        vm.createDir(ARTIFACT_ROOT, true);
        sPath = string.concat(ARTIFACT_ROOT, "/", name, ".json");
        if (vm.exists(sPath)) vm.removeFile(sPath);
    }

    /// The Safe's own `getTransactionHash` of the MultiSend DELEGATECALL of
    /// `payload`, so the hash `run()` and `verify()` return is checked against
    /// the Safe rather than against `LibSafeTx`.
    /// @param payload The MultiSend payload, packed by hand (operation, to,
    /// value, data length, data per call).
    /// @param nonce The Safe nonce the hash is at.
    /// @return The hash.
    function multiSendHash(bytes memory payload, uint256 nonce) internal view returns (bytes32) {
        return sSafe.getTransactionHash(
            LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY,
            0,
            abi.encodeWithSignature("multiSend(bytes)", payload),
            Enum.Operation.DelegateCall,
            0,
            0,
            0,
            address(0),
            address(0),
            nonce
        );
    }

    /// `multiSendHash` of the two calls `ExampleSafeBundleScript` authors by
    /// default.
    /// @param nonce The Safe nonce the hash is at.
    /// @return The hash.
    function expectedBundleHash(uint256 nonce) internal view returns (bytes32) {
        return multiSendHash(
            abi.encodePacked(
                uint8(0),
                address(sRecorder),
                uint256(0),
                uint256(5),
                bytes("first"),
                uint8(0),
                address(sRecorder),
                uint256(0),
                uint256(6),
                bytes("second")
            ),
            nonce
        );
    }

    /// The Safe's own `getTransactionHash` of the first call alone, made
    /// directly: a CALL to the recorder with its value and data.
    /// @param nonce The Safe nonce the hash is at.
    /// @return The hash.
    function expectedFirstCallHash(uint256 nonce) internal view returns (bytes32) {
        return sSafe.getTransactionHash(
            address(sRecorder), 0, bytes("first"), Enum.Operation.Call, 0, 0, 0, address(0), address(0), nonce
        );
    }

    /// `setUpFork`, and the example script writing to `name`'s artifact path.
    /// @param name The artifact's file name.
    function setUpScript(string memory name) internal {
        setUpFork(name);
        sScript = new ExampleSafeBundleScript(sSafe, sRecorder, sPath);
    }

    /// `run()` executes the bundle through the Safe as one MultiSend
    /// transaction, consuming exactly one nonce, and writes an artifact that
    /// `verify()` accepts. Both return the MultiSend `safeTxHash` the signers
    /// sign: `run()` at the nonce before execution, `verify()` at the live one.
    function testRunExecutesWritesAndVerifies() external {
        setUpScript("run");
        uint256 nonce = sSafe.nonce();
        assertEq(sScript.run(), expectedBundleHash(nonce));

        assertEq(sRecorder.callCount(), 2);
        assertEq(sRecorder.calls(0).caller, address(sSafe));
        assertEq(sRecorder.calls(0).data, bytes("first"));
        assertEq(sRecorder.calls(1).caller, address(sSafe));
        assertEq(sRecorder.calls(1).data, bytes("second"));
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sScript.verify(sPath), expectedBundleHash(nonce + 1));
    }

    /// A one-transaction bundle is signed as that transaction called directly,
    /// as the Safe Transaction Builder proposes it, not as a MultiSend of one:
    /// `run()` and `verify()` return the Safe's hash of the direct CALL, and
    /// `run()` executes it from the Safe at one nonce.
    function testRunSingleTransactionIsDirectCall() external {
        setUpScript("single");
        sScript.setFirstCallOnly(true);
        uint256 nonce = sSafe.nonce();
        bytes32 direct = expectedFirstCallHash(nonce);
        assertNotEq(
            direct,
            multiSendHash(abi.encodePacked(uint8(0), address(sRecorder), uint256(0), uint256(5), bytes("first")), nonce)
        );

        vm.expectEmit(address(sSafe));
        emit Safe.ExecutionSuccess(direct, 0);
        assertEq(sScript.run(), direct);

        assertEq(sRecorder.callCount(), 1);
        assertEq(sRecorder.calls(0).caller, address(sSafe));
        assertEq(sRecorder.calls(0).data, bytes("first"));
        assertEq(sSafe.nonce(), nonce + 1);
        assertEq(sScript.verify(sPath), expectedFirstCallHash(nonce + 1));
    }

    /// A transaction's value reaches its target: the bundle is executed with
    /// the value the artifact carries, not replayed without it.
    function testRunCarriesValue() external {
        setUpScript("value");
        vm.deal(address(sSafe), 1 ether);
        sScript.setSecondCallValue(0.25 ether);

        sScript.run();

        assertEq(sRecorder.calls(1).value, 0.25 ether);
        assertEq(address(sRecorder).balance, 0.25 ether);
        sScript.verify(sPath);
    }

    /// `run()` refuses when the bundle cannot be shown reversible, after the
    /// bundle executed and its post-state held, and writes no artifact for it.
    function testRunRefusesIrreversibleBundle() external {
        setUpFork("reversible");
        sScript = new IrreversibleExampleSafeBundleScript(sSafe, sRecorder, sPath);

        vm.expectRevert(IrreversibleExampleSafeBundleScript.NotReversible.selector);
        sScript.run();
        assertFalse(vm.exists(sPath));
    }

    /// A refused `run()` leaves no artifact even where an earlier run wrote
    /// one: the stale artifact is removed before anything is authored.
    function testRunRefusalRemovesStaleArtifact() external {
        setUpFork("stale");
        vm.writeFile(sPath, "stale artifact");
        sScript = new IrreversibleExampleSafeBundleScript(sSafe, sRecorder, sPath);

        vm.expectRevert(IrreversibleExampleSafeBundleScript.NotReversible.selector);
        sScript.run();
        assertFalse(vm.exists(sPath));
    }

    /// A script that keeps the default `assertReversible` runs to completion:
    /// the default proves nothing and refuses nothing.
    function testRunAcceptsDefaultReversibility() external {
        setUpScript("default-reversible");

        sScript.run();

        assertEq(sRecorder.callCount(), 2);
    }

    /// The artifact names the bundle: its `meta.name` is the script's
    /// `bundleName`.
    function testRunWritesBundleName() external {
        setUpScript("name");

        sScript.run();

        assertEq(vm.parseJsonString(vm.readFile(sPath), ".meta.name"), "Example bundle");
    }

    /// The written artifact is the bundle itself: parsed back and executed by
    /// the Safe's owners, it makes exactly the calls `run()` executed.
    function testArtifactExecutesTheAuthoredBundle() external {
        setUpScript("execute");
        sScript.run();
        uint256 simulated = sRecorder.callCount();

        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sPath));
        assertEq(artifactSafe, address(sSafe));
        LibSafeFork.executeBundle(vm, sSafe, txs);

        assertEq(sRecorder.callCount(), simulated + 2);
        assertEq(sRecorder.calls(simulated).data, bytes("first"));
        assertEq(sRecorder.calls(simulated + 1).data, bytes("second"));
    }

    /// `run()` refuses when `preflight` refuses, before deriving the bundle,
    /// and executes nothing.
    function testRunRefusesUnauthorableState() external {
        setUpScript("preflight-run");
        sScript.setRefusePreflight(true);

        vm.expectRevert(ExampleSafeBundleScript.NotAuthorable.selector);
        sScript.run();
        assertEq(sRecorder.callCount(), 0);
    }

    /// `run()` refuses when the simulated bundle does not leave the state it
    /// exists to produce, and writes no artifact for it.
    function testRunRefusesMissingPostState() external {
        setUpScript("post-state");
        // A call already recorded means the bundle's two leave three.
        vm.prank(address(sSafe));
        (bool ok,) = address(sRecorder).call("earlier");
        assertTrue(ok);

        vm.expectRevert(abi.encodeWithSelector(ExampleSafeBundleScript.PostStateMissing.selector, uint256(3)));
        sScript.run();
        assertFalse(vm.exists(sPath));
    }

    /// `run()` refuses when a transaction reverts: the Safe executing the
    /// MultiSend refuses the whole bundle with `GS013`, exactly as it would on
    /// chain.
    function testRunRefusesRevertingTransaction() external {
        setUpScript("reverting");
        sScript.setSecondCallData("revert");

        vm.expectRevert(bytes("GS013"));
        sScript.run();
    }

    /// `bundle()` returns exactly the transactions `run()` executes through the
    /// Safe: same target, value, data and operation, in order.
    function testBundleIsWhatRunExecutes() external {
        setUpScript("bundle");
        vm.deal(address(sSafe), 1 ether);
        sScript.setSecondCallValue(0.25 ether);

        SafeTx[] memory txs = sScript.bundle();
        sScript.run();

        assertEq(txs.length, sRecorder.callCount());
        for (uint256 i = 0; i < txs.length; i++) {
            MockCallRecorder.Call memory executed = sRecorder.calls(i);
            assertEq(txs[i].to, address(sRecorder));
            assertEq(executed.caller, address(sSafe));
            assertEq(txs[i].value, executed.value);
            assertEq(txs[i].data, executed.data);
            assertEq(uint8(txs[i].operation), uint8(Enum.Operation.Call));
        }
    }

    /// `bundle()` refuses when `preflight` refuses, before deriving the
    /// bundle.
    function testBundleRefusesUnauthorableState() external {
        setUpScript("preflight-bundle");
        sScript.setRefusePreflight(true);

        vm.expectRevert(ExampleSafeBundleScript.NotAuthorable.selector);
        sScript.bundle();
    }

    /// `verify()` refuses an artifact whose transactions differ from the
    /// bundle re-derived from live state.
    function testVerifyRefusesChangedBundle() external {
        setUpScript("changed");
        sScript.run();
        sScript.setSecondCallData("other");

        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "data"));
        sScript.verify(sPath);
    }

    /// `verify()` refuses an artifact authored for another Safe.
    function testVerifyRefusesOtherSafe() external {
        setUpScript("other-safe");
        sScript.run();
        address[] memory owners = new address[](1);
        owners[0] = makeAddr("otherOwner");
        sScript.setSafe(LibForkSafe.deploy(owners, 1));

        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "safe"));
        sScript.verify(sPath);
    }

    /// `verify()` refuses when `preflight` refuses, before deriving the
    /// bundle or reading the artifact.
    function testVerifyRefusesUnauthorableState() external {
        setUpScript("preflight-verify");
        sScript.run();
        sScript.setRefusePreflight(true);

        vm.expectRevert(ExampleSafeBundleScript.NotAuthorable.selector);
        sScript.verify(sPath);
    }

    /// `verify()` checks the artifact at the path it is given, not the one
    /// `run()` writes to.
    function testVerifyReadsGivenPath() external {
        setUpScript("given-path");
        sScript.run();
        string memory copy = string.concat(ARTIFACT_ROOT, "/given-path-copy.json");
        vm.copyFile(sPath, copy);
        vm.writeFile(sPath, "not an artifact");

        sScript.verify(copy);
    }

    /// `setUpFork`, and the recording script writing to `name`'s artifact
    /// and record paths, with no record at its path.
    /// @param name The artifact's file name.
    /// @return The record path.
    function setUpRecordingScript(string memory name) internal returns (string memory) {
        setUpFork(name);
        string memory record = string.concat(ARTIFACT_ROOT, "/", name, ".record.json");
        if (vm.exists(record)) vm.removeFile(record);
        sScript = new RecordingExampleSafeBundleScript(sSafe, sRecorder, sPath, record);
        return record;
    }

    /// The default hooks write no descriptions and no record: the run's own
    /// directory holds only the artifact.
    function testRunDefaultWritesNoDescriptionsAndNoRecord() external {
        setUpFork("undescribed");
        string memory dir = string.concat(ARTIFACT_ROOT, "/undescribed-dir");
        if (vm.exists(dir)) vm.removeDir(dir, true);
        vm.createDir(dir, true);
        sPath = string.concat(dir, "/bundle.json");
        sScript = new ExampleSafeBundleScript(sSafe, sRecorder, sPath);

        sScript.run();

        assertEq(vm.readDir(dir).length, 1);
        string memory json = vm.readFile(sPath);
        assertFalse(vm.keyExistsJson(json, ".transactions[0].description"));
        assertFalse(vm.keyExistsJson(json, ".transactions[1].description"));
    }

    /// `bundleDescriptions` is written as each transaction's description,
    /// read before the bundle executes, and the artifact still verifies.
    function testRunWritesDescriptions() external {
        setUpRecordingScript("described");
        uint256 nonce = sSafe.nonce();

        sScript.run();

        string memory json = vm.readFile(sPath);
        assertEq(vm.parseJsonString(json, ".transactions[0].description"), "first after 0 calls");
        assertEq(vm.parseJsonString(json, ".transactions[1].description"), "second \"quoted\"");
        assertEq(sRecorder.callCount(), 2);
        assertEq(sScript.verify(sPath), expectedBundleHash(nonce + 1));
    }

    /// `bundleRecord` is written to `recordPath`, replacing a stale record,
    /// with the bundle's hash and the nonce it consumes, read before the
    /// bundle executes.
    function testRunWritesRecord() external {
        string memory record = setUpRecordingScript("recorded");
        vm.writeFile(record, "stale record");
        uint256 nonce = sSafe.nonce();

        bytes32 authored = sScript.run();

        string memory json = vm.readFile(record);
        assertEq(vm.parseJsonBytes32(json, ".hash"), authored);
        assertEq(authored, expectedBundleHash(nonce));
        assertEq(vm.parseJsonUint(json, ".nonce"), nonce);
        assertEq(vm.parseJsonUint(json, ".calls"), 0);
    }

    /// A refused `run()` removes a stale record along with a stale artifact.
    function testRunRefusalRemovesStaleRecord() external {
        string memory record = setUpRecordingScript("stale-record");
        vm.writeFile(sPath, "stale artifact");
        vm.writeFile(record, "stale record");
        sScript.setRefusePreflight(true);

        vm.expectRevert(ExampleSafeBundleScript.NotAuthorable.selector);
        sScript.run();
        assertFalse(vm.exists(sPath));
        assertFalse(vm.exists(record));
    }

    /// An empty bundle executes nothing, consumes no nonce, returns zero and
    /// leaves neither artifact nor record, stale ones removed.
    function testRunEmptyBundleIsNoOp() external {
        string memory record = setUpRecordingScript("empty");
        vm.writeFile(sPath, "stale artifact");
        vm.writeFile(record, "stale record");
        sScript.setEmpty(true);
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.bundle().length, 0);
        assertEq(sScript.run(), bytes32(0));

        assertEq(sSafe.nonce(), nonce);
        assertEq(sRecorder.callCount(), 0);
        assertFalse(vm.exists(sPath));
        assertFalse(vm.exists(record));
    }
}
