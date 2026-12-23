// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {SubgraphSourceVm} from "../concrete/SubgraphSourceVm.sol";

/// @title LibSubgraphSnapshotFile
/// @notice Writes a `DECLARED_STATE_SUBGRAPH` file and serves it from a `SubgraphSourceVm`.
library LibSubgraphSnapshotFile {
    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    string internal constant DIR = "fixture-lib/subgraph-snapshot-file";

    function indexedTarget(address target) internal pure returns (string memory) {
        return string.concat("\"", VM.toString(target), "\"");
    }

    function set(address target, bytes32 key, bytes32[] memory hints) internal pure returns (string memory) {
        string memory list = "";
        for (uint256 i = 0; i < hints.length; i++) {
            list = string.concat(list, i == 0 ? "\"" : ",\"", VM.toString(hints[i]), "\"");
        }
        return string.concat("\"", VM.toString(target), "\":{\"", VM.toString(key), "\":[", list, "]}");
    }

    function dataSource(address target, uint256 startBlock, bool indexedFromCreation)
        internal
        pure
        returns (string memory)
    {
        return string.concat(
            "\"",
            VM.toString(target),
            "\":{\"startBlock\":",
            VM.toString(startBlock),
            ",\"indexedFromCreation\":",
            indexedFromCreation ? "true" : "false",
            "}"
        );
    }

    function subgraph(string memory subgraphName, string memory dataSources) internal pure returns (string memory) {
        return string.concat("\"", subgraphName, "\":{", dataSources, "}");
    }

    function write(
        string memory name,
        uint256 indexedBlock,
        string memory indexedTargets,
        string memory sets,
        string memory dataSources
    ) internal returns (Vm) {
        return write(name, indexedBlock, indexedTargets, sets, dataSources, "");
    }

    /// `name` is the file's own, so tests running at once never share one.
    function write(
        string memory name,
        uint256 indexedBlock,
        string memory indexedTargets,
        string memory sets,
        string memory dataSources,
        string memory subgraphs
    ) internal returns (Vm) {
        string memory path = string.concat(DIR, "/", name, ".json");
        VM.createDir(DIR, true);
        VM.writeFile(
            path,
            string.concat(
                "{\"block\":",
                VM.toString(indexedBlock),
                ",\"indexed\":[",
                indexedTargets,
                "],\"sets\":{",
                sets,
                "},\"dataSources\":{",
                dataSources,
                "},\"subgraphs\":{",
                subgraphs,
                "}}"
            )
        );
        return Vm(address(new SubgraphSourceVm(path)));
    }
}
