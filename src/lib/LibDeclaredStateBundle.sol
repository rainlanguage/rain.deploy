// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {ITimelockOperations} from "../interface/ITimelockOperations.sol";
import {PlannedCall} from "../interface/IResourceKind.sol";
import {IPreStateChecker} from "../interface/IPreStateChecker.sol";
import {IMigrationRegistryV5, Prerequisite} from "../interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "./LibDeclaredState.sol";
import {SafeTx} from "./LibSafeTx.sol";
import {LibMigrationRegistryDeploy} from "../generated/LibMigrationRegistryDeploy.sol";

struct DeclaredStateBundle {
    SafeTx[] txs;
    string[] descriptions;
    bytes32 expectedStateHash;
    uint256 pinnedBlock;
    bytes32 migration;
    TimelockBatch batch;
}

struct TimelockBatch {
    address timelock;
    address[] targets;
    uint256[] values;
    bytes[] payloads;
    string[] descriptions;
    bytes32 salt;
    bytes32 id;
}

library LibDeclaredStateBundle {
    error TimelockedCallWithoutBatch(uint256 index, address timelock, address target, bytes data);
    error CallGatedByOtherTimelock(uint256 index, address timelock, address gatedBy, address target, bytes data);
    error CallNotAuthorisedByRootSafe(uint256 index, address target, bytes data, bytes reason);
    error PlanSpansTwoTimelocks(address first, address second);

    /// `staleOperations` are cancelled on `batch.timelock` before its schedule;
    /// a zero `batch.timelock` schedules nothing.
    function build(
        DeclaredStatePlan memory planned,
        address checker,
        address rootSafe,
        bytes32 namespace,
        bytes32 expectedStateHash,
        uint256 pinnedBlock,
        TimelockBatch memory batch,
        bytes32[] memory staleOperations
    ) internal view returns (DeclaredStateBundle memory) {
        uint256 length = txCount(planned, batch.timelock, staleOperations);
        SafeTx[] memory txs = new SafeTx[](length);
        string[] memory descriptions = new string[](length);
        txs[0] = SafeTx({
            to: checker,
            value: 0,
            data: abi.encodeCall(IPreStateChecker.check, (planned.checks)),
            operation: Enum.Operation.Call
        });
        descriptions[0] = "pre-state guard";
        uint256 cursor = 1;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            PlannedCall memory plannedCall = planned.calls[i];
            if (plannedCall.timelock != address(0)) continue;
            txs[cursor] =
                SafeTx({to: plannedCall.target, value: 0, data: plannedCall.data, operation: Enum.Operation.Call});
            descriptions[cursor++] = plannedCall.description;
        }
        if (batch.timelock != address(0)) appendBatch(txs, descriptions, cursor, batch, staleOperations);
        bytes32 migration = keccak256(abi.encode(expectedStateHash, pinnedBlock));
        txs[length - 1] = registryRecord(rootSafe, namespace, migration);
        descriptions[length - 1] = "migration registry record";
        return DeclaredStateBundle({
            txs: txs,
            descriptions: descriptions,
            expectedStateHash: expectedStateHash,
            pinnedBlock: pinnedBlock,
            migration: migration,
            batch: batch
        });
    }

    /// The guard, the direct calls, the cancels and schedule, and the registry
    /// record.
    function txCount(DeclaredStatePlan memory planned, address timelock, bytes32[] memory staleOperations)
        internal
        pure
        returns (uint256)
    {
        uint256 count = 2;
        if (timelock != address(0)) count += staleOperations.length + 1;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            address gate = planned.calls[i].timelock;
            if (gate == address(0)) {
                count++;
            } else if (gate != timelock) {
                revert TimelockedCallWithoutBatch(i, gate, planned.calls[i].target, planned.calls[i].data);
            }
        }
        return count;
    }

    /// The one timelock gating the plan's calls, zero when none is.
    function soleTimelock(DeclaredStatePlan memory planned) internal pure returns (address) {
        address timelock = address(0);
        for (uint256 i = 0; i < planned.calls.length; i++) {
            address gate = planned.calls[i].timelock;
            if (gate == address(0) || gate == timelock) continue;
            if (timelock != address(0)) revert PlanSpansTwoTimelocks(timelock, gate);
            timelock = gate;
        }
        return timelock;
    }

    function appendBatch(
        SafeTx[] memory txs,
        string[] memory descriptions,
        uint256 cursor,
        TimelockBatch memory batch,
        bytes32[] memory stale
    ) internal view {
        for (uint256 i = 0; i < stale.length; i++) {
            txs[cursor] = SafeTx({
                to: batch.timelock,
                value: 0,
                data: abi.encodeCall(ITimelockOperations.cancel, (stale[i])),
                operation: Enum.Operation.Call
            });
            descriptions[cursor++] = string.concat(
                "cancel stale operation ",
                Strings.toHexString(uint256(stale[i]), 32),
                " on timelock ",
                Strings.toChecksumHexString(batch.timelock)
            );
        }
        txs[cursor] = SafeTx({
            to: batch.timelock,
            value: 0,
            data: abi.encodeCall(
                ITimelockOperations.scheduleBatch,
                (
                    batch.targets,
                    batch.values,
                    batch.payloads,
                    bytes32(0),
                    batch.salt,
                    ITimelockOperations(batch.timelock).getMinDelay()
                )
            ),
            operation: Enum.Operation.Call
        });
        descriptions[cursor++] = string.concat(
            "schedule operation ",
            Strings.toHexString(uint256(batch.id), 32),
            " on timelock ",
            Strings.toChecksumHexString(batch.timelock),
            ": ",
            joinDescriptions(batch.descriptions)
        );
    }

    function registryRecord(address rootSafe, bytes32 namespace, bytes32 migration)
        internal
        view
        returns (SafeTx memory)
    {
        address registry = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: rootSafe,
            namespace: namespace,
            migration: IMigrationRegistryV5(registry).headV5(rootSafe, namespace)
        });
        return SafeTx({
            to: registry,
            value: 0,
            data: abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5, (rootSafe, namespace, migration, prerequisites, "")
            ),
            operation: Enum.Operation.Call
        });
    }

    /// The guard comes first inside the batch so the pre-state is checked at
    /// execution, after the delay. Calls not gated by any timelock follow the
    /// timelocked ones, depending on them. The salt is the expected-state hash,
    /// so the id is recomputable from the declaration and the chain.
    function timelockBatch(
        address timelock,
        address checker,
        DeclaredStatePlan memory planned,
        bytes32 expectedStateHash
    ) internal pure returns (TimelockBatch memory) {
        uint256 length = planned.calls.length + 1;
        address[] memory targets = new address[](length);
        uint256[] memory values = new uint256[](length);
        bytes[] memory payloads = new bytes[](length);
        string[] memory descriptions = new string[](length);
        targets[0] = checker;
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (planned.checks));
        descriptions[0] = "pre-state guard";
        uint256 cursor = 1;
        for (uint256 pass = 0; pass < 2; pass++) {
            address gate = pass == 0 ? timelock : address(0);
            for (uint256 i = 0; i < planned.calls.length; i++) {
                if (planned.calls[i].timelock != timelock && planned.calls[i].timelock != address(0)) {
                    revert CallGatedByOtherTimelock(
                        i, timelock, planned.calls[i].timelock, planned.calls[i].target, planned.calls[i].data
                    );
                }
                if (planned.calls[i].timelock != gate) continue;
                targets[cursor] = planned.calls[i].target;
                payloads[cursor] = planned.calls[i].data;
                descriptions[cursor++] = planned.calls[i].description;
            }
        }
        bytes32 salt = expectedStateHash;
        bytes32 id = ITimelockOperations(timelock).hashOperationBatch(targets, values, payloads, bytes32(0), salt);
        return TimelockBatch({
            timelock: timelock,
            targets: targets,
            values: values,
            payloads: payloads,
            descriptions: descriptions,
            salt: salt,
            id: id
        });
    }

    function executeCalldata(TimelockBatch memory batch) internal pure returns (bytes memory) {
        return abi.encodeCall(
            ITimelockOperations.executeBatch, (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
        );
    }

    function executeJson(Vm vm, TimelockBatch memory batch) internal view returns (string memory) {
        return string.concat(
            "{\"chainId\":",
            vm.toString(block.chainid),
            ",\"to\":\"",
            vm.toString(batch.timelock),
            "\",\"value\":\"0\",\"operationId\":\"",
            vm.toString(batch.id),
            "\",\"data\":\"",
            vm.toString(executeCalldata(batch)),
            "\",\"descriptions\":",
            descriptionsJson(batch.descriptions),
            "}"
        );
    }

    function joinDescriptions(string[] memory items) internal pure returns (string memory) {
        string memory out = "";
        for (uint256 i = 0; i < items.length; i++) {
            out = string.concat(out, i == 0 ? "" : "; ", items[i]);
        }
        return out;
    }

    function descriptionsJson(string[] memory items) internal pure returns (string memory) {
        string memory out = "[";
        for (uint256 i = 0; i < items.length; i++) {
            out = string.concat(out, i == 0 ? "" : ",", "\"", Strings.escapeJSON(items[i]), "\"");
        }
        return string.concat(out, "]");
    }

    function recordJson(Vm vm, DeclaredStateBundle memory bundle, bytes32 hash, uint256 nonce)
        internal
        pure
        returns (string memory)
    {
        string memory descriptions = "[";
        for (uint256 i = 0; i < bundle.descriptions.length; i++) {
            descriptions =
                string.concat(descriptions, i == 0 ? "" : ",", "\"", Strings.escapeJSON(bundle.descriptions[i]), "\"");
        }
        string memory operation = "null";
        if (bundle.batch.timelock != address(0)) {
            operation = string.concat(
                "{\"timelock\":\"",
                vm.toString(bundle.batch.timelock),
                "\",\"salt\":\"",
                vm.toString(bundle.batch.salt),
                "\",\"operationId\":\"",
                vm.toString(bundle.batch.id),
                "\"}"
            );
        }
        return string.concat(
            "{\"bundleHash\":\"",
            vm.toString(hash),
            "\",\"nonce\":",
            vm.toString(nonce),
            ",\"pinnedBlock\":",
            vm.toString(bundle.pinnedBlock),
            ",\"expectedStateHash\":\"",
            vm.toString(bundle.expectedStateHash),
            "\",\"migration\":\"",
            vm.toString(bundle.migration),
            "\",\"operation\":",
            operation,
            ",\"descriptions\":",
            descriptions,
            "]}"
        );
    }
}
