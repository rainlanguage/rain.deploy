// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle} from "../lib/LibDeclaredStateBundle.sol";
import {LibSafeFork} from "../lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "../lib/LibSafeTxBuilderJson.sol";

abstract contract DeclaredStateBundleScript is Script {
    error ReplanNotEmpty(uint256 calls);

    function declaredState() internal virtual returns (DeclaredState memory);

    function rootSafe() internal view virtual returns (Safe);

    /// Comes from the generated PreStateChecker deploy lib once W1 cuts it.
    function preStateChecker() internal view virtual returns (address);

    function migrationNamespace() internal pure virtual returns (bytes32);

    function bundleDir() internal pure virtual returns (string memory);

    function round() internal pure virtual returns (string memory);

    function run() external returns (bytes32) {
        DeclaredState memory state = declaredState();
        string memory base = string.concat(bundleDir(), "/", vm.toString(state.chainId), "-", round());
        string memory bundlePath = string.concat(base, ".json");
        string memory recordPath = string.concat(base, ".record.json");
        if (vm.exists(bundlePath)) vm.removeFile(bundlePath);
        if (vm.exists(recordPath)) vm.removeFile(recordPath);

        Safe safe = rootSafe();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(state);
        if (planned.calls.length == 0) {
            console2.log("Plan is empty: chain matches the declaration.");
            return bytes32(0);
        }
        DeclaredStateBundle memory bundle = LibDeclaredStateBundle.build(
            planned,
            preStateChecker(),
            address(safe),
            migrationNamespace(),
            keccak256(bytes(LibDeclaredState.expectedStateJson(state))),
            block.number
        );
        LibDeclaredStateBundle.requireAuthorised(vm, address(safe), bundle.txs);

        uint256 nonce = safe.nonce();
        bytes32 hash = LibDeclaredStateBundle.bundleHash(safe, bundle);
        LibSafeFork.executeBundle(vm, safe, bundle.txs);
        DeclaredStatePlan memory replanned = LibDeclaredState.plan(state);
        if (replanned.calls.length != 0) revert ReplanNotEmpty(replanned.calls.length);

        vm.writeFile(
            bundlePath,
            LibSafeTxBuilderJson.toJson(vm, address(safe), block.chainid, round(), bundle.txs, bundle.descriptions)
        );
        vm.writeFile(recordPath, LibDeclaredStateBundle.recordJson(vm, bundle, hash, nonce));
        console2.log("Bundle:", bundlePath);
        console2.log("Record:", recordPath);
        console2.log("Bundle SafeTxHash:", vm.toString(hash));
        return hash;
    }
}
