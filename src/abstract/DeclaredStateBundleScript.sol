// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../lib/LibDeclaredStateBundle.sol";
import {LibSafeFork} from "../lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "../lib/LibSafeTxBuilderJson.sol";

abstract contract DeclaredStateBundleScript is Script {
    error ReplanNotEmpty(uint256 calls);
    error TimelockRequired();
    error DirectCallsWhileOperationScheduled(bytes32 id, uint256 calls);
    error OperationDoneButPlanNotEmpty(bytes32 id);
    error TimelockExecuteFailed(bytes32 id, bytes reason);

    function declaredState() internal virtual returns (DeclaredState memory);

    function rootSafe() internal view virtual returns (Safe);

    /// The deployed PreStateChecker on this chain.
    function preStateChecker() internal view virtual returns (address);

    function migrationNamespace() internal pure virtual returns (bytes32);

    function bundleDir() internal pure virtual returns (string memory);

    function round() internal pure virtual returns (string memory);

    /// The timelock the root Safe proposes to; zero when nothing is timelocked.
    function timelock() internal view virtual returns (address) {
        return address(0);
    }

    /// Operation ids that may still be pending on `timelock()`; any pending one
    /// that is not this plan's operation is cancelled beside the new schedule.
    function knownOperations() internal view virtual returns (bytes32[] memory) {
        return new bytes32[](0);
    }

    function run() external returns (bytes32) {
        DeclaredState memory state = declaredState();
        string memory base = string.concat(bundleDir(), "/", vm.toString(state.chainId), "-", round());
        string memory bundlePath = string.concat(base, ".json");
        string memory recordPath = string.concat(base, ".record.json");
        string memory executePath = string.concat(base, ".execute.json");
        if (vm.exists(bundlePath)) vm.removeFile(bundlePath);
        if (vm.exists(recordPath)) vm.removeFile(recordPath);
        if (vm.exists(executePath)) vm.removeFile(executePath);

        Safe safe = rootSafe();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(state);
        if (planned.calls.length == 0) {
            console2.log("Plan is empty: chain matches the declaration.");
            return bytes32(0);
        }
        bytes32 expectedStateHash = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));

        TimelockBatch memory batch;
        uint256 direct = directCount(planned);
        if (direct != planned.calls.length) {
            batch = timelockBatch(state, safe, planned, expectedStateHash);
            TimelockController.OperationState status =
                TimelockController(payable(batch.timelock)).getOperationState(batch.id);
            if (status != TimelockController.OperationState.Unset && direct != 0) {
                revert DirectCallsWhileOperationScheduled(batch.id, direct);
            }
            if (status == TimelockController.OperationState.Waiting) {
                console2.log("Timelock operation pending:", vm.toString(batch.id));
                console2.log(
                    "Ready at timestamp:", TimelockController(payable(batch.timelock)).getTimestamp(batch.id)
                );
                return bytes32(0);
            }
            if (status == TimelockController.OperationState.Ready) {
                executeAndReplan(state, batch);
                vm.writeFile(executePath, LibDeclaredStateBundle.executeJson(vm, batch));
                console2.log("Permissionless execute:", executePath);
                return batch.id;
            }
            if (status == TimelockController.OperationState.Done) {
                revert OperationDoneButPlanNotEmpty(batch.id);
            }
        }

        DeclaredStateBundle memory bundle = LibDeclaredStateBundle.build(
            planned,
            preStateChecker(),
            address(safe),
            migrationNamespace(),
            expectedStateHash,
            block.number,
            batch,
            staleOperations(batch)
        );
        LibDeclaredStateBundle.requireAuthorised(vm, address(safe), bundle.txs);

        uint256 nonce = safe.nonce();
        bytes32 hash = LibDeclaredStateBundle.bundleHash(safe, bundle);
        LibSafeFork.executeBundle(vm, safe, bundle.txs);
        if (batch.timelock != address(0)) {
            vm.warp(TimelockController(payable(batch.timelock)).getTimestamp(batch.id));
            executeAndReplan(state, batch);
        } else {
            requireEmptyReplan(state);
        }

        vm.writeFile(
            bundlePath,
            LibSafeTxBuilderJson.toJson(vm, address(safe), block.chainid, round(), bundle.txs, bundle.descriptions)
        );
        vm.writeFile(recordPath, LibDeclaredStateBundle.recordJson(vm, bundle, hash, nonce));
        console2.log("Bundle:", bundlePath);
        console2.log("Record:", recordPath);
        console2.log("Bundle SafeTxHash:", vm.toString(hash));
        if (batch.timelock != address(0)) console2.log("Timelock operation:", vm.toString(batch.id));
        return hash;
    }

    function directCount(DeclaredStatePlan memory planned) internal pure returns (uint256) {
        uint256 direct = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (!planned.calls[i].timelocked) direct++;
        }
        return direct;
    }

    /// The batch is built from the state its guard will see at execution: the
    /// plan's direct calls already applied.
    function timelockBatch(
        DeclaredState memory state,
        Safe safe,
        DeclaredStatePlan memory planned,
        bytes32 expectedStateHash
    ) internal returns (TimelockBatch memory) {
        address timelockAddress = timelock();
        if (timelockAddress == address(0)) revert TimelockRequired();
        uint256 snapshot = vm.snapshotState();
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelocked) continue;
            vm.prank(address(safe));
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success, bytes memory reason) = planned.calls[i].target.call(planned.calls[i].data);
            if (!success) {
                revert LibDeclaredStateBundle.CallNotAuthorisedByRootSafe(
                    i, planned.calls[i].target, planned.calls[i].data, reason
                );
            }
        }
        DeclaredStatePlan memory afterDirect = LibDeclaredState.plan(state);
        TimelockBatch memory batch =
            LibDeclaredStateBundle.timelockBatch(timelockAddress, preStateChecker(), afterDirect, expectedStateHash);
        vm.revertToStateAndDelete(snapshot);
        return batch;
    }

    function staleOperations(TimelockBatch memory batch) internal view returns (bytes32[] memory) {
        if (batch.timelock == address(0)) return new bytes32[](0);
        bytes32[] memory known = knownOperations();
        bytes32[] memory stale = new bytes32[](known.length);
        uint256 count = 0;
        for (uint256 i = 0; i < known.length; i++) {
            if (known[i] == batch.id) continue;
            if (TimelockController(payable(batch.timelock)).isOperationPending(known[i])) stale[count++] = known[i];
        }
        assembly ("memory-safe") {
            mstore(stale, count)
        }
        return stale;
    }

    /// Execution is permissionless, so it is sent from this script, not the Safe.
    function executeAndReplan(DeclaredState memory state, TimelockBatch memory batch) internal {
        // slither-disable-next-line low-level-calls
        (bool success, bytes memory reason) = batch.timelock.call(LibDeclaredStateBundle.executeCalldata(batch));
        if (!success) revert TimelockExecuteFailed(batch.id, reason);
        requireEmptyReplan(state);
    }

    function requireEmptyReplan(DeclaredState memory state) internal view {
        DeclaredStatePlan memory replanned = LibDeclaredState.plan(state);
        if (replanned.calls.length != 0) revert ReplanNotEmpty(replanned.calls.length);
    }
}
