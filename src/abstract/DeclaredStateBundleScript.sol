// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {ERC165Checker} from "@openzeppelin-contracts-5.7.0/utils/introspection/ERC165Checker.sol";
import {ITimelockOperations} from "../interface/ITimelockOperations.sol";
import {ITimelockResourceKind} from "../interface/ITimelockResourceKind.sol";
import {PlannedCall, Resource} from "../interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../lib/LibDeclaredStateBundle.sol";
import {SafeTx} from "../lib/LibSafeTx.sol";
import {LibPreStateCheckerDeploy} from "../generated/LibPreStateCheckerDeploy.sol";
import {SafeQueueBundleScript} from "./SafeQueueBundleScript.sol";

abstract contract DeclaredStateBundleScript is SafeQueueBundleScript {
    error ReplanNotEmpty(uint256 calls);
    error DirectCallAfterDirectCalls(string label, address target, bytes data);
    error ResourceGatedByTwoTimelocks(string label, address first, address second);
    error DirectCallsWhileOperationScheduled(bytes32 id, uint256 calls);
    error OperationsPartlyScheduled(bytes32 scheduled, bytes32 unscheduled);
    error OperationDoneButPlanNotEmpty(bytes32 id);
    error TimelockExecuteFailed(bytes32 id, bytes reason);
    error TimelockExecutorsNotDeclared(address timelock);

    function declaredState() internal view virtual returns (DeclaredState memory);

    function migrationNamespace() internal pure virtual returns (bytes32) {
        return keccak256("rain.deploy.declared-state");
    }

    function bundleDir() internal pure virtual returns (string memory) {
        return "out";
    }

    function round() internal pure virtual returns (string memory) {
        return "declared-state";
    }

    /// Operation ids that may still be pending on a planned call's timelock; any
    /// pending one that is not that timelock's operation is cancelled beside the
    /// new schedule.
    function knownOperations() internal view virtual returns (bytes32[] memory) {
        return new bytes32[](0);
    }

    function safe() internal view override returns (Safe) {
        return Safe(payable(declaredState().rootSafe));
    }

    /// Every batch already scheduled: executes the ready ones instead of
    /// authoring a bundle.
    function run() public override returns (bytes32) {
        string memory executePath = string.concat(pathBase(), ".execute.json");
        if (vm.exists(executePath)) vm.removeFile(executePath);
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(state);
        uint256 direct = directCount(planned);
        if (direct != planned.calls.length) {
            TimelockBatch[] memory batches =
                timelockBatches(state, planned, keccak256(bytes(LibDeclaredState.expectedStateJson(state))));
            if (scheduledOperations(batches, direct)) {
                if (vm.exists(artifactPath())) vm.removeFile(artifactPath());
                if (vm.exists(recordPath())) vm.removeFile(recordPath());
                return executeReady(state, batches, executePath);
            }
        }
        return super.run();
    }

    function preflight() internal view override {}

    function authorBundle() internal override returns (SafeTx[] memory) {
        if (LibDeclaredState.plan(declaredState()).calls.length == 0) return new SafeTx[](0);
        return declaredBundle().txs;
    }

    function bundleDescriptions() internal override returns (string[] memory) {
        return declaredBundle().descriptions;
    }

    function bundleRecord(bytes32 bundleSafeTxHash, uint256 nonce) internal override returns (string memory) {
        return LibDeclaredStateBundle.recordJson(vm, declaredBundle(), bundleSafeTxHash, nonce);
    }

    /// The scheduled batches execute once the longest delay has passed.
    function assertPostState() internal override {
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(state);
        if (planned.calls.length != 0 && directCount(planned) == 0) {
            TimelockBatch[] memory batches =
                timelockBatches(state, planned, keccak256(bytes(LibDeclaredState.expectedStateJson(state))));
            uint256 readyAt = 0;
            for (uint256 i = 0; i < batches.length; i++) {
                uint256 timestamp = ITimelockOperations(batches[i].timelock).getTimestamp(batches[i].id);
                if (timestamp > readyAt) readyAt = timestamp;
            }
            vm.warp(readyAt);
            for (uint256 i = 0; i < batches.length; i++) {
                execute(state, batches[i]);
                console2.log("Timelock:", vm.toString(batches[i].timelock));
                console2.log("Timelock operation:", vm.toString(batches[i].id));
            }
        }
        requireEmptyReplan(state);
    }

    function artifactPath() internal view override returns (string memory) {
        return string.concat(pathBase(), ".json");
    }

    function recordPath() internal view override returns (string memory) {
        return string.concat(pathBase(), ".record.json");
    }

    function bundleName() internal pure override returns (string memory) {
        return round();
    }

    function pathBase() internal view returns (string memory) {
        return string.concat(bundleDir(), "/", vm.toString(declaredState().chainId), "-", round());
    }

    function declaredBundle() internal returns (DeclaredStateBundle memory) {
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(state);
        bytes32 stateHash = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        TimelockBatch[] memory batches = new TimelockBatch[](0);
        if (directCount(planned) != planned.calls.length) batches = timelockBatches(state, planned, stateHash);
        return LibDeclaredStateBundle.build(
            planned,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            state.rootSafe,
            migrationNamespace(),
            stateHash,
            block.number,
            batches,
            staleOperations(batches)
        );
    }

    function directCount(DeclaredStatePlan memory planned) internal pure returns (uint256) {
        uint256 direct = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock == address(0)) direct++;
        }
        return direct;
    }

    /// True when every batch is already scheduled; false when none is.
    function scheduledOperations(TimelockBatch[] memory batches, uint256 direct) internal view returns (bool) {
        bytes32 scheduled = bytes32(0);
        bytes32 unscheduled = bytes32(0);
        bool anyScheduled = false;
        bool anyUnscheduled = false;
        for (uint256 i = 0; i < batches.length; i++) {
            ITimelockOperations.OperationState status =
                ITimelockOperations(batches[i].timelock).getOperationState(batches[i].id);
            if (status == ITimelockOperations.OperationState.Done) revert OperationDoneButPlanNotEmpty(batches[i].id);
            if (status == ITimelockOperations.OperationState.Unset) {
                anyUnscheduled = true;
                unscheduled = batches[i].id;
            } else {
                anyScheduled = true;
                scheduled = batches[i].id;
            }
        }
        if (!anyScheduled) return false;
        if (direct != 0) revert DirectCallsWhileOperationScheduled(scheduled, direct);
        if (anyUnscheduled) revert OperationsPartlyScheduled(scheduled, unscheduled);
        return true;
    }

    /// Ready operations are executed and written out for their declared senders; waiting ones are logged.
    function executeReady(DeclaredState memory state, TimelockBatch[] memory batches, string memory executePath)
        internal
        returns (bytes32)
    {
        string memory executes = "[";
        uint256 executed = 0;
        bool waiting = false;
        bytes32 first = bytes32(0);
        for (uint256 i = 0; i < batches.length; i++) {
            ITimelockOperations timelockController = ITimelockOperations(batches[i].timelock);
            if (timelockController.getOperationState(batches[i].id) == ITimelockOperations.OperationState.Waiting) {
                waiting = true;
                console2.log("Timelock operation pending:", vm.toString(batches[i].id));
                console2.log("Ready at timestamp:", timelockController.getTimestamp(batches[i].id));
                continue;
            }
            address executor = execute(state, batches[i]);
            if (executor == address(0)) {
                console2.log("Executable by anyone:", vm.toString(batches[i].id));
            } else {
                console2.log("Executable only by the declared executors, e.g.", executor);
            }
            if (executed == 0) first = batches[i].id;
            executes =
                string.concat(executes, executed == 0 ? "" : ",", LibDeclaredStateBundle.executeJson(vm, batches[i]));
            executed++;
        }
        if (executed != 0) {
            vm.writeFile(executePath, string.concat(executes, "]"));
            console2.log("Execute calldata:", executePath);
        }
        if (!waiting) requireEmptyReplan(state);
        return first;
    }

    /// One batch per timelock, each built from the state its guard will see at
    /// execution: the plan's direct calls already applied. A batch's guard
    /// covers only the resources it changes, so its id does not move when
    /// another batch executes first.
    function timelockBatches(DeclaredState memory state, DeclaredStatePlan memory planned, bytes32 expectedStateHash)
        internal
        returns (TimelockBatch[] memory)
    {
        uint256 snapshot = vm.snapshotState();
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock != address(0)) continue;
            vm.prank(state.rootSafe);
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success, bytes memory reason) = planned.calls[i].target.call(planned.calls[i].data);
            if (!success) {
                revert LibDeclaredStateBundle.CallNotAuthorisedByRootSafe(
                    i, planned.calls[i].target, planned.calls[i].data, reason
                );
            }
        }
        (address[] memory gates, address[] memory timelocks) = resourceGates(state);
        TimelockBatch[] memory batches = new TimelockBatch[](timelocks.length);
        for (uint256 t = 0; t < timelocks.length; t++) {
            batches[t] = LibDeclaredStateBundle.timelockBatch(
                timelocks[t],
                LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
                LibDeclaredState.plan(gatedState(state, gates, timelocks[t])),
                expectedStateHash
            );
        }
        vm.revertToStateAndDelete(snapshot);
        return batches;
    }

    /// The resources gated by `timelock`.
    function gatedState(DeclaredState memory state, address[] memory gates, address timelock)
        internal
        pure
        returns (DeclaredState memory)
    {
        uint256 count = 0;
        for (uint256 i = 0; i < gates.length; i++) {
            if (gates[i] == timelock) count++;
        }
        Resource[] memory resources = new Resource[](count);
        uint256 cursor = 0;
        for (uint256 i = 0; i < gates.length; i++) {
            if (gates[i] == timelock) resources[cursor++] = state.resources[i];
        }
        return DeclaredState({chainId: state.chainId, rootSafe: state.rootSafe, resources: resources});
    }

    /// `gates[i]` is the timelock gating resource `i`'s remaining calls, zero
    /// when it has none; `timelocks` are the distinct gates in resource order.
    function resourceGates(DeclaredState memory state) internal view returns (address[] memory, address[] memory) {
        address[] memory gates = new address[](state.resources.length);
        address[] memory timelocks = new address[](state.resources.length);
        uint256 count = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            Resource[] memory single = new Resource[](1);
            single[0] = state.resources[i];
            PlannedCall[] memory calls =
            LibDeclaredState.plan(DeclaredState({chainId: state.chainId, rootSafe: state.rootSafe, resources: single}))
            .calls;
            for (uint256 j = 0; j < calls.length; j++) {
                if (calls[j].timelock == address(0)) {
                    revert DirectCallAfterDirectCalls(state.resources[i].label, calls[j].target, calls[j].data);
                }
                if (gates[i] == address(0)) {
                    gates[i] = calls[j].timelock;
                } else if (gates[i] != calls[j].timelock) {
                    revert ResourceGatedByTwoTimelocks(state.resources[i].label, gates[i], calls[j].timelock);
                }
            }
            if (gates[i] == address(0)) continue;
            bool seen = false;
            for (uint256 k = 0; k < count; k++) {
                if (timelocks[k] == gates[i]) seen = true;
            }
            if (!seen) timelocks[count++] = gates[i];
        }
        assembly ("memory-safe") {
            mstore(timelocks, count)
        }
        return (gates, timelocks);
    }

    function staleOperations(TimelockBatch[] memory batches) internal view returns (bytes32[][] memory) {
        bytes32[][] memory stale = new bytes32[][](batches.length);
        if (batches.length == 0) return stale;
        bytes32[] memory known = knownOperations();
        for (uint256 b = 0; b < batches.length; b++) {
            bytes32[] memory pending = new bytes32[](known.length);
            uint256 count = 0;
            for (uint256 i = 0; i < known.length; i++) {
                if (known[i] == batches[b].id) continue;
                if (ITimelockOperations(batches[b].timelock).isOperationPending(known[i])) {
                    pending[count++] = known[i];
                }
            }
            assembly ("memory-safe") {
                mstore(pending, count)
            }
            stale[b] = pending;
        }
        return stale;
    }

    /// Sent from this script when the declaration opens execution, otherwise
    /// pranked as the first declared executor holding the role.
    function execute(DeclaredState memory state, TimelockBatch memory batch) internal returns (address) {
        address executor = declaredExecutor(state, batch.timelock);
        if (executor != address(0)) vm.prank(executor);
        // slither-disable-next-line low-level-calls
        (bool success, bytes memory reason) = batch.timelock.call(LibDeclaredStateBundle.executeCalldata(batch));
        if (!success) revert TimelockExecuteFailed(batch.id, reason);
        return executor;
    }

    /// Zero when the declaration opens execution to anyone.
    function declaredExecutor(DeclaredState memory state, address timelock) internal view returns (address) {
        for (uint256 i = 0; i < state.resources.length; i++) {
            address kind = address(state.resources[i].kind);
            if (!ERC165Checker.supportsInterface(kind, type(ITimelockResourceKind).interfaceId)) continue;
            (bool declared, address[] memory executors) =
                ITimelockResourceKind(kind).declaredExecutors(state.resources[i].data, timelock);
            if (!declared) continue;
            if (executors.length == 0) revert TimelockExecutorsNotDeclared(timelock);
            for (uint256 j = 0; j < executors.length; j++) {
                if (executors[j] == address(0)) return address(0);
            }
            bytes32 role = ITimelockOperations(timelock).EXECUTOR_ROLE();
            for (uint256 j = 0; j < executors.length; j++) {
                if (ITimelockOperations(timelock).hasRole(role, executors[j])) {
                    return executors[j];
                }
            }
            return executors[0];
        }
        revert TimelockExecutorsNotDeclared(timelock);
    }

    function requireEmptyReplan(DeclaredState memory state) internal view {
        DeclaredStatePlan memory replanned = LibDeclaredState.plan(state);
        if (replanned.calls.length != 0) revert ReplanNotEmpty(replanned.calls.length);
    }
}
