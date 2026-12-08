// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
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

library LibDeclaredStateBundle {
    error EmptyPlan();
    error TimelockedCallUnsupported(uint256 index, address target, bytes data);
    error CallNotAuthorisedByRootSafe(uint256 index, address target, bytes data, bytes reason);

    function build(
        DeclaredStatePlan memory planned,
        address checker,
        address rootSafe,
        bytes32 namespace,
        bytes32 expectedStateHash,
        uint256 pinnedBlock
    ) internal view returns (DeclaredStateBundle memory) {
        if (planned.calls.length == 0) revert EmptyPlan();
        bytes32 migration = keccak256(abi.encode(expectedStateHash, pinnedBlock));
        uint256 length = planned.calls.length + 2;
        SafeTx[] memory txs = new SafeTx[](length);
        string[] memory descriptions = new string[](length);
        txs[0] = SafeTx({
            to: checker,
            value: 0,
            data: abi.encodeCall(IPreStateChecker.check, (planned.checks)),
            operation: Enum.Operation.Call
        });
        descriptions[0] = "pre-state guard";
        for (uint256 i = 0; i < planned.calls.length; i++) {
            PlannedCall memory plannedCall = planned.calls[i];
            if (plannedCall.timelocked) revert TimelockedCallUnsupported(i, plannedCall.target, plannedCall.data);
            txs[i + 1] =
                SafeTx({to: plannedCall.target, value: 0, data: plannedCall.data, operation: Enum.Operation.Call});
            descriptions[i + 1] = plannedCall.description;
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
