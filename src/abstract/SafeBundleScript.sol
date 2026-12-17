// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";

import {LibSafeTx, SafeTx} from "../lib/LibSafeTx.sol";
import {LibSafeFork} from "../lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "../lib/LibSafeTxBuilderJson.sol";

/// @title SafeBundleScript
/// @notice A Safe bundle script, with the authoring and the verification
/// inherited rather than rewritten per script. A script supplies the bundle and
/// the state it must leave; this supplies the rest:
///
/// - `run()` authors the bundle for the Safe on the selected fork: refuses an
///   unauthorable state (`preflight`), builds the transactions
///   (`authorBundle`), executes them through the Safe, requires the state the
///   bundle exists to produce (`assertPostState`), proves the bundle
///   reversible (`assertReversible`, optional), writes the Safe Transaction
///   Builder JSON to `artifactPath()` and logs and returns the bundle's
///   `safeTxHash` (`LibSafeTx.bundleSafeTxHash`) at the Safe's nonce before
///   execution — the hash the signers' devices show.
/// - `verify(jsonPath)` re-derives the bundle from live state and refuses an
///   artifact whose transactions, chain or Safe differ from it, then logs and
///   returns the hash at the live nonce.
///
/// Both entry points derive the bundle through the SAME hooks, so the artifact
/// a signer loads and the bundle `verify` holds it to cannot drift apart.
///
/// A script is the hooks and nothing else:
///
/// ```solidity
/// contract GrantRole is SafeBundleScript {
///     function safe() internal view override returns (Safe) { ... }
///     function preflight() internal view override { ... }
///     function authorBundle() internal view override returns (SafeTx[] memory) { ... }
///     function assertPostState() internal view override { ... }
///     function artifactPath() internal view override returns (string memory) { ... }
///     function bundleName() internal pure override returns (string memory) { ... }
/// }
/// ```
abstract contract SafeBundleScript is Script {
    /// The Safe that executes the bundle on the selected chain.
    /// @return The Safe.
    function safe() internal view virtual returns (Safe);

    /// Reverts unless the selected chain is in a state the bundle can be
    /// authored against: the migration has not already run, its prerequisites
    /// have, the Safe holds what the bundle spends.
    function preflight() internal view virtual;

    /// The bundle's transactions, every one a CALL, derived from live state.
    /// @return The transactions, in execution order.
    function authorBundle() internal view virtual returns (SafeTx[] memory);

    /// Reverts unless the selected fork, after the simulated bundle, is in the
    /// state the bundle exists to produce.
    function assertPostState() internal view virtual;

    /// Reverts unless the executed bundle can be undone by the Safe at its live
    /// threshold, for a bundle whose script proves that (an n+1 reversal, for
    /// example `LibSafeFork.simulateNPlus1`). Runs on the fork the bundle
    /// executed on, after its post-state holds and before the artifact is
    /// written, so a bundle that fails it leaves no artifact to sign. A bundle
    /// with nothing to prove keeps this default.
    function assertReversible() internal virtual {}

    /// Where `run()` writes the Safe Transaction Builder JSON.
    /// @return The path.
    function artifactPath() internal view virtual returns (string memory);

    /// The bundle's name, written to the JSON's `meta.name`.
    /// @return The name.
    function bundleName() internal pure virtual returns (string memory);

    /// Per-transaction descriptions written to the JSON, one per transaction
    /// of `authorBundle()`, read before the bundle executes. Empty writes none.
    /// @return The descriptions.
    function bundleDescriptions() internal view virtual returns (string[] memory) {
        return new string[](0);
    }

    /// Where `run()` writes `bundleRecord`. Empty writes no record.
    /// @return The path.
    function recordPath() internal view virtual returns (string memory) {
        return "";
    }

    /// The record `run()` writes to `recordPath()`, read before the bundle
    /// executes.
    /// The record takes the bundle's `safeTxHash` and the nonce it consumes.
    /// @return The record.
    function bundleRecord(bytes32, uint256) internal view virtual returns (string memory) {
        return "";
    }

    /// Authors the bundle on the selected fork, executes it through the Safe as
    /// its owners would, requires its post-state, proves it reversible,
    /// writes the artifact and logs its hash.
    ///
    /// The bundle is EXECUTED, not replayed call by call: the Safe runs the
    /// transaction whose `safeTxHash` the signers sign (`LibSafeTx.bundleTx`),
    /// with every transaction's value, so the post-state is the state those
    /// exact bytes produce. The fork's nonce moves; the logged hash is at the
    /// nonce the signers will sign at.
    ///
    /// Any file already at `artifactPath()` or `recordPath()` is removed first, so a run that
    /// refuses leaves nothing behind for a signer to load.
    /// An empty bundle executes and writes nothing.
    /// @return The bundle's `safeTxHash` at the nonce before execution, or
    /// zero for an empty bundle.
    function run() external returns (bytes32) {
        string memory path = artifactPath();
        if (vm.exists(path)) vm.removeFile(path);
        string memory record = recordPath();
        bool hasRecord = bytes(record).length != 0;
        if (hasRecord && vm.exists(record)) vm.removeFile(record);
        SafeTx[] memory txs = bundle();
        if (txs.length == 0) {
            console2.log("Bundle is empty: nothing to do.");
            return bytes32(0);
        }
        Safe bundleSafe = safe();
        uint256 nonce = bundleSafe.nonce();
        bytes32 bundleSafeTxHash = LibSafeTx.bundleSafeTxHash(bundleSafe, txs, nonce);
        string[] memory descriptions = bundleDescriptions();
        string memory recordJson = hasRecord ? bundleRecord(bundleSafeTxHash, nonce) : "";
        LibSafeFork.executeBundle(vm, bundleSafe, txs);
        assertPostState();
        assertReversible();
        string memory json =
            LibSafeTxBuilderJson.toJson(vm, address(bundleSafe), block.chainid, bundleName(), txs, descriptions);
        vm.writeFile(path, json);
        if (hasRecord) {
            vm.writeFile(record, recordJson);
            console2.log("Record:", record);
        }
        console2.log("==== TX BUILDER JSON BEGIN ====");
        console2.log(json);
        console2.log("==== TX BUILDER JSON END ====");
        console2.log("Safe:", address(bundleSafe));
        console2.log("Chain:", block.chainid);
        console2.log("Nonce:", nonce);
        console2.log("Transactions:", txs.length);
        console2.log("Bundle SafeTxHash:", vm.toString(bundleSafeTxHash));
        console2.log("Artifact:", path);
        return bundleSafeTxHash;
    }

    /// The bundle's transactions after `preflight`, as `run()` executes them.
    /// @return The transactions, in execution order.
    function bundle() public view returns (SafeTx[] memory) {
        preflight();
        return authorBundle();
    }

    /// Re-derives the bundle from live state and refuses an artifact that
    /// differs from it in its transactions, its chain or its Safe, then logs
    /// and returns the hash at the live nonce.
    /// @param jsonPath The artifact to check.
    /// @return The bundle's `safeTxHash` at the live nonce.
    function verify(string calldata jsonPath) external view returns (bytes32) {
        SafeTx[] memory expected = bundle();
        Safe bundleSafe = safe();
        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(jsonPath), address(bundleSafe), expected);
        bytes32 bundleSafeTxHash = LibSafeTx.bundleSafeTxHash(bundleSafe, expected, bundleSafe.nonce());
        console2.log("Artifact verified against live state.");
        console2.log("Bundle SafeTxHash:", vm.toString(bundleSafeTxHash));
        return bundleSafeTxHash;
    }
}
