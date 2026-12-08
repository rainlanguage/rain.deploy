// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {PlannedCall} from "../interface/IResourceKind.sol";
import {IPreStateChecker} from "../interface/IPreStateChecker.sol";
import {IMigrationRegistryV5, Prerequisite} from "../interface/IMigrationRegistryV5.sol";
import {DeclaredStatePlan} from "./LibDeclaredState.sol";
import {LibSafeTx, SafeTx} from "./LibSafeTx.sol";
import {LibMigrationRegistryDeploy} from "./LibMigrationRegistryDeploy.sol";

struct DeclaredStateBundle {
    SafeTx[] txs;
    string[] descriptions;
    bytes32 expectedStateHash;
    uint256 pinnedBlock;
    bytes32 migration;
}

/// `timelock` zero means the bundle schedules nothing.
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
    error TimelockedCallWithoutBatch(uint256 index, address target, bytes data);
    error DirectCallAfterDirectCalls(uint256 index, address target, bytes data);
    error CallNotAuthorisedByRootSafe(uint256 index, address target, bytes data, bytes reason);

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
        bytes32 migration = keccak256(abi.encode(expectedStateHash, pinnedBlock));
        uint256 direct = 0;
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (!planned.calls[i].timelocked) {
                direct++;
            } else if (batch.timelock == address(0)) {
                revert TimelockedCallWithoutBatch(i, planned.calls[i].target, planned.calls[i].data);
            }
        }
        uint256 scheduled = batch.timelock == address(0) ? 0 : staleOperations.length + 1;
        uint256 length = direct + scheduled + 2;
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
            if (plannedCall.timelocked) continue;
            txs[cursor] =
                SafeTx({to: plannedCall.target, value: 0, data: plannedCall.data, operation: Enum.Operation.Call});
            descriptions[cursor++] = plannedCall.description;
        }
        if (scheduled != 0) {
            for (uint256 i = 0; i < staleOperations.length; i++) {
                txs[cursor] = SafeTx({
                    to: batch.timelock,
                    value: 0,
                    data: abi.encodeCall(TimelockController.cancel, (staleOperations[i])),
                    operation: Enum.Operation.Call
                });
                descriptions[cursor++] = string.concat(
                    "cancel stale timelock operation ", Strings.toHexString(uint256(staleOperations[i]), 32)
                );
            }
            txs[cursor] = SafeTx({
                to: batch.timelock,
                value: 0,
                data: abi.encodeCall(
                    TimelockController.scheduleBatch,
                    (
                        batch.targets,
                        batch.values,
                        batch.payloads,
                        bytes32(0),
                        batch.salt,
                        TimelockController(payable(batch.timelock)).getMinDelay()
                    )
                ),
                operation: Enum.Operation.Call
            });
            descriptions[cursor++] = string.concat(
                "schedule timelock batch ",
                Strings.toHexString(uint256(batch.id), 32),
                ": ",
                joinDescriptions(batch.descriptions)
            );
        }
        address registry = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: rootSafe,
            namespace: namespace,
            migration: IMigrationRegistryV5(registry).headV5(rootSafe, namespace)
        });
        txs[length - 1] = SafeTx({
            to: registry,
            value: 0,
            data: abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (rootSafe, namespace, migration, prerequisites, abi.encode(expectedStateHash, pinnedBlock))
            ),
            operation: Enum.Operation.Call
        });
        descriptions[length - 1] = "migration registry record";
        return DeclaredStateBundle({
            txs: txs,
            descriptions: descriptions,
            expectedStateHash: expectedStateHash,
            pinnedBlock: pinnedBlock,
            migration: migration
        });
    }

    /// The guard comes first inside the batch so the pre-state is checked at
    /// execution, after the delay. Salt is the expected-state hash, so the id is
    /// recomputable from the declaration and the chain.
    function timelockBatch(
        address timelock,
        address checker,
        DeclaredStatePlan memory planned,
        bytes32 expectedStateHash
    ) internal view returns (TimelockBatch memory) {
        uint256 length = planned.calls.length + 1;
        address[] memory targets = new address[](length);
        uint256[] memory values = new uint256[](length);
        bytes[] memory payloads = new bytes[](length);
        string[] memory descriptions = new string[](length);
        targets[0] = checker;
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (planned.checks));
        descriptions[0] = "pre-state guard";
        for (uint256 i = 0; i < planned.calls.length; i++) {
            if (!planned.calls[i].timelocked) {
                revert DirectCallAfterDirectCalls(i, planned.calls[i].target, planned.calls[i].data);
            }
            targets[i + 1] = planned.calls[i].target;
            payloads[i + 1] = planned.calls[i].data;
            descriptions[i + 1] = planned.calls[i].description;
        }
        bytes32 id = TimelockController(payable(timelock))
            .hashOperationBatch(targets, values, payloads, bytes32(0), expectedStateHash);
        return TimelockBatch({
            timelock: timelock,
            targets: targets,
            values: values,
            payloads: payloads,
            descriptions: descriptions,
            salt: expectedStateHash,
            id: id
        });
    }

    function executeCalldata(TimelockBatch memory batch) internal pure returns (bytes memory) {
        return abi.encodeCall(
            TimelockController.executeBatch, (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt)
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

    function requireAuthorised(Vm vm, address rootSafe, SafeTx[] memory txs) internal {
        uint256 snapshot = vm.snapshotState();
        for (uint256 i = 0; i < txs.length; i++) {
            vm.prank(rootSafe);
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success, bytes memory reason) = txs[i].to.call{value: txs[i].value}(txs[i].data);
            if (!success) revert CallNotAuthorisedByRootSafe(i, txs[i].to, txs[i].data, reason);
        }
        vm.revertToStateAndDelete(snapshot);
    }

    function bundleHash(Safe rootSafe, DeclaredStateBundle memory bundle) internal view returns (bytes32) {
        return LibSafeTx.bundleSafeTxHash(rootSafe, bundle.txs, rootSafe.nonce());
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
            "\",\"descriptions\":",
            descriptions,
            "]}"
        );
    }
}
