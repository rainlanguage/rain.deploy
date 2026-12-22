// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {console2} from "forge-std-1.17.0/src/console2.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {ITimelockOperations} from "../interface/ITimelockOperations.sol";
import {PlannedCall} from "../interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle, TimelockBatch} from "../lib/LibDeclaredStateBundle.sol";
import {LibBlockSearch} from "../lib/LibBlockSearch.sol";
import {SafeTx} from "../lib/LibSafeTx.sol";
import {LibPreStateCheckerDeploy} from "../generated/LibPreStateCheckerDeploy.sol";
import {SafeQueueBundleScript} from "./SafeQueueBundleScript.sol";
import {DeclaredStates} from "./DeclaredStates.sol";

abstract contract DeclaredStateBundleScript is SafeQueueBundleScript, DeclaredStates {
    error ReplanNotEmpty(uint256 calls);
    error DirectCallsWhileOperationScheduled(bytes32 id, PlannedCall[] calls);
    error OperationDoneButPlanNotEmpty(bytes32 id);
    error TimelockExecuteFailed(bytes32 id, bytes reason);

    function migrationNamespace() internal pure virtual returns (bytes32) {
        return keccak256("rain.deploy.declared-state");
    }

    function bundleDir() internal pure virtual returns (string memory) {
        return "out";
    }

    function round() internal pure virtual returns (string memory) {
        return "declared-state";
    }

    function safe() internal view override returns (Safe) {
        return Safe(payable(declaredState().rootSafe));
    }

    /// An already scheduled batch is executed when ready instead of authoring
    /// a bundle.
    function run() public override returns (bytes32) {
        string memory executePath = string.concat(pathBase(), ".execute.json");
        if (vm.exists(executePath)) vm.removeFile(executePath);
        if (vm.exists(artifactPath())) vm.removeFile(artifactPath());
        if (vm.exists(recordPath())) vm.removeFile(recordPath());
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(vm, state);
        address timelock = gate(state, planned);
        if (timelock != address(0)) {
            TimelockBatch memory batch = timelockBatch(state, planned, timelock);
            ITimelockOperations.OperationState status = ITimelockOperations(timelock).getOperationState(batch.id);
            if (status == ITimelockOperations.OperationState.Done) revert OperationDoneButPlanNotEmpty(batch.id);
            if (status != ITimelockOperations.OperationState.Unset) {
                PlannedCall[] memory direct = directCalls(planned);
                if (direct.length != 0) revert DirectCallsWhileOperationScheduled(batch.id, direct);
                return executeReady(state, batch, executePath);
            }
        }
        return super.run();
    }

    function preflight() internal view override {}

    function authorBundle() internal override returns (SafeTx[] memory) {
        if (LibDeclaredState.plan(vm, declaredState()).calls.length == 0) return new SafeTx[](0);
        return declaredBundle().txs;
    }

    function bundleDescriptions() internal override returns (string[] memory) {
        return declaredBundle().descriptions;
    }

    function bundleRecord(bytes32 bundleSafeTxHash, uint256 nonce) internal override returns (string memory) {
        return LibDeclaredStateBundle.recordJson(vm, declaredBundle(), bundleSafeTxHash, nonce);
    }

    function assertPostState() internal override {
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(vm, state);
        address timelock = gate(state, planned);
        if (timelock != address(0)) {
            TimelockBatch memory batch = timelockBatch(state, planned, timelock);
            if (directCount(planned) != 0) revert ReplanNotEmpty(planned.calls.length);
            vm.warp(ITimelockOperations(timelock).getTimestamp(batch.id));
            execute(batch);
            console2.log("Timelock:", vm.toString(timelock));
            console2.log("Timelock operation:", vm.toString(batch.id));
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

    function pathBase() internal view virtual returns (string memory) {
        return string.concat(bundleDir(), "/", vm.toString(declaredState().chainId), "-", round());
    }

    function declaredBundle() internal returns (DeclaredStateBundle memory) {
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(vm, state);
        address timelock = gate(state, planned);
        TimelockBatch memory batch;
        bytes32[] memory stale = new bytes32[](0);
        if (timelock != address(0)) {
            batch = timelockBatch(state, planned, timelock);
            stale = staleOperations(batch);
        }
        return LibDeclaredStateBundle.build(
            planned,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            state.rootSafe,
            migrationNamespace(),
            expectedStateHash(state),
            block.number,
            batch,
            stale
        );
    }

    function expectedStateHash(DeclaredState memory state) internal pure returns (bytes32) {
        return keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
    }

    function directCount(DeclaredStatePlan memory planned) internal pure returns (uint256) {
        uint256 direct = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock == address(0)) direct++;
        }
        return direct;
    }

    function directCalls(DeclaredStatePlan memory planned) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory direct = new PlannedCall[](directCount(planned));
        uint256 cursor = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock == address(0)) direct[cursor++] = planned.calls[i];
        }
        return direct;
    }

    /// The timelock a planned call names, else the one declared gate the whole plan replays through.
    function gate(DeclaredState memory state, DeclaredStatePlan memory planned) internal returns (address) {
        address named = LibDeclaredStateBundle.soleTimelock(planned);
        if (named != address(0)) return named;
        (bool failed, uint256 index, bytes memory reason) = safeAloneFailure(state.rootSafe, planned);
        if (!failed) return address(0);
        address[] memory gates = declaredGates(state);
        address able = address(0);
        for (uint256 g = 0; g < gates.length; g++) {
            if (declaredEarlier(gates, g) || !replays(state.rootSafe, gates[g], planned)) continue;
            if (able != address(0)) revert LibDeclaredStateBundle.PlanAuthorisedByTwoGates(able, gates[g]);
            able = gates[g];
        }
        if (able == address(0)) {
            revert LibDeclaredStateBundle.CallNotAuthorisedByRootSafe(
                index, planned.calls[index].target, planned.calls[index].data, reason
            );
        }
        return able;
    }

    function declaredGates(DeclaredState memory state) internal view returns (address[] memory) {
        address[] memory gates = new address[](state.resources.length);
        uint256 count = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            // slither-disable-next-line calls-loop
            address declared = state.resources[i].kind.gate(state.resources[i].data);
            if (declared != address(0)) gates[count++] = declared;
        }
        assembly ("memory-safe") {
            mstore(gates, count)
        }
        return gates;
    }

    function declaredEarlier(address[] memory gates, uint256 index) internal pure returns (bool) {
        for (uint256 k = 0; k < index; k++) {
            if (gates[k] == gates[index]) return true;
        }
        return false;
    }

    /// The first call the root Safe alone cannot make, the plan replayed in order.
    function safeAloneFailure(address rootSafe, DeclaredStatePlan memory planned)
        internal
        returns (bool, uint256, bytes memory)
    {
        bool failed = false;
        uint256 index = 0;
        bytes memory reason;
        uint256 snapshot = vm.snapshotState();
        for (uint256 i = 0; i < planned.calls.length; i++) {
            vm.prank(rootSafe);
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success, bytes memory data) = planned.calls[i].target.call(planned.calls[i].data);
            if (!success) {
                failed = true;
                index = i;
                reason = data;
                break;
            }
        }
        vm.revertToStateAndDelete(snapshot);
        return (failed, index, reason);
    }

    /// Whether the plan replays whole in order, each call from the root Safe and else from `candidate`.
    function replays(address rootSafe, address candidate, DeclaredStatePlan memory planned) internal returns (bool) {
        bool whole = true;
        uint256 snapshot = vm.snapshotState();
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (makes(rootSafe, planned.calls[i]) || makes(candidate, planned.calls[i])) continue;
            whole = false;
            break;
        }
        vm.revertToStateAndDelete(snapshot);
        return whole;
    }

    function makes(address account, PlannedCall memory plannedCall) internal returns (bool) {
        vm.prank(account);
        // slither-disable-next-line calls-loop,low-level-calls
        (bool success,) = plannedCall.target.call(plannedCall.data);
        return success;
    }

    /// Ready: executed and written out for anyone to send. Waiting: logged.
    function executeReady(DeclaredState memory state, TimelockBatch memory batch, string memory executePath)
        internal
        returns (bytes32)
    {
        ITimelockOperations timelockController = ITimelockOperations(batch.timelock);
        if (timelockController.getOperationState(batch.id) == ITimelockOperations.OperationState.Waiting) {
            console2.log("Timelock operation pending:", vm.toString(batch.id));
            console2.log("Ready at timestamp:", timelockController.getTimestamp(batch.id));
            return bytes32(0);
        }
        execute(batch);
        console2.log("Executable by anyone:", vm.toString(batch.id));
        vm.writeFile(executePath, LibDeclaredStateBundle.executeJson(vm, batch));
        console2.log("Execute calldata:", executePath);
        requireEmptyReplan(state);
        return batch.id;
    }

    /// The batch is built from the state its guard will see at execution: the
    /// plan's direct calls already applied. A direct call the root Safe cannot
    /// make moves into the batch, after the timelocked calls.
    function timelockBatch(DeclaredState memory state, DeclaredStatePlan memory planned, address timelock)
        internal
        returns (TimelockBatch memory)
    {
        uint256 snapshot = vm.snapshotState();
        bool[] memory deferred = new bool[](planned.calls.length);
        bytes[] memory reasons = new bytes[](planned.calls.length);
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (planned.calls[i].timelock != address(0)) continue;
            vm.prank(state.rootSafe);
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success, bytes memory reason) = planned.calls[i].target.call(planned.calls[i].data);
            if (!success) {
                deferred[i] = true;
                reasons[i] = reason;
            }
        }
        TimelockBatch memory batch = LibDeclaredStateBundle.timelockBatch(
            timelock,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            LibDeclaredState.plan(vm, state),
            expectedStateHash(state)
        );
        vm.revertToStateAndDelete(snapshot);
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (!deferred[i]) continue;
            if (!carries(batch, planned.calls[i])) {
                revert LibDeclaredStateBundle.CallNotAuthorisedByRootSafe(
                    i, planned.calls[i].target, planned.calls[i].data, reasons[i]
                );
            }
            planned.calls[i].timelock = timelock;
        }
        return batch;
    }

    function carries(TimelockBatch memory batch, PlannedCall memory plannedCall) internal pure returns (bool) {
        for (uint256 k = 1; k < batch.targets.length; k++) {
            if (batch.targets[k] == plannedCall.target && keccak256(batch.payloads[k]) == keccak256(plannedCall.data)) {
                return true;
            }
        }
        return false;
    }

    function staleOperations(TimelockBatch memory batch) internal returns (bytes32[] memory) {
        return staleOperationsIn(batch, scheduledLogs(batch.timelock));
    }

    /// The timelock's `CallScheduled` logs.
    function scheduledLogs(address timelock) internal virtual returns (VmSafe.EthGetLogs[] memory) {
        if (LibBlockSearch.remoteCodeHash(vm, timelock, block.number) == bytes32(0)) {
            return new VmSafe.EthGetLogs[](0);
        }
        uint256 deployBlock = LibBlockSearch.findDeployBlock(vm, timelock, timelock.codehash, 0);
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = ITimelockOperations.CallScheduled.selector;
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](0);
        uint256 pageBlocks = logsPageBlocks();
        for (uint256 from = deployBlock; from <= block.number; from += pageBlocks) {
            uint256 to = from + pageBlocks - 1;
            if (to > block.number) to = block.number;
            logs = concatLogs(logs, vm.eth_getLogs(from, to, timelock, topics));
        }
        return logs;
    }

    function logsPageBlocks() internal view virtual returns (uint256) {
        return 10000;
    }

    function concatLogs(VmSafe.EthGetLogs[] memory a, VmSafe.EthGetLogs[] memory b)
        internal
        pure
        returns (VmSafe.EthGetLogs[] memory)
    {
        VmSafe.EthGetLogs[] memory joined = new VmSafe.EthGetLogs[](a.length + b.length);
        for (uint256 i = 0; i < a.length; i++) {
            joined[i] = a[i];
        }
        for (uint256 i = 0; i < b.length; i++) {
            joined[a.length + i] = b[i];
        }
        return joined;
    }

    /// Pending operations this generator scheduled on the batch's timelock
    /// (index 0 calls the pre-state checker) other than the batch's own.
    function staleOperationsIn(TimelockBatch memory batch, VmSafe.EthGetLogs[] memory logs)
        internal
        view
        returns (bytes32[] memory)
    {
        bytes32[] memory pending = new bytes32[](logs.length);
        uint256 count = 0;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[2] != bytes32(0)) continue;
            (address target,,,,) = abi.decode(logs[i].data, (address, uint256, bytes, bytes32, uint256));
            if (target != LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS) continue;
            bytes32 id = logs[i].topics[1];
            if (id == batch.id || listed(pending, count, id)) continue;
            if (ITimelockOperations(batch.timelock).isOperationPending(id)) pending[count++] = id;
        }
        assembly ("memory-safe") {
            mstore(pending, count)
        }
        return pending;
    }

    function listed(bytes32[] memory ids, uint256 count, bytes32 id) internal pure returns (bool) {
        for (uint256 i = 0; i < count; i++) {
            if (ids[i] == id) return true;
        }
        return false;
    }

    function execute(TimelockBatch memory batch) internal {
        // slither-disable-next-line low-level-calls
        (bool success, bytes memory reason) = batch.timelock.call(LibDeclaredStateBundle.executeCalldata(batch));
        if (!success) revert TimelockExecuteFailed(batch.id, reason);
    }

    function requireEmptyReplan(DeclaredState memory state) internal view {
        DeclaredStatePlan memory replanned = LibDeclaredState.plan(vm, state);
        if (replanned.calls.length != 0) revert ReplanNotEmpty(replanned.calls.length);
    }
}
