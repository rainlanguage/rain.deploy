// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {DataSource} from "./LibDeclaredState.sol";

/// A deploy repo's subgraph manifest for one network: rain.deploy's handlers and schema over the repo's declared
/// data sources.
library LibSubgraphManifest {
    string internal constant HEADER = "/declared/header.yaml";
    string internal constant DATA_SOURCE = "/declared/data-source.yaml";

    string internal constant FRAMEWORK_DIR = "FRAMEWORK_DIR";
    string internal constant NAME = "DATA_SOURCE_NAME";
    string internal constant NETWORK = "DATA_SOURCE_NETWORK";
    string internal constant ADDRESS = "DATA_SOURCE_ADDRESS";
    string internal constant START_BLOCK = "DATA_SOURCE_START_BLOCK";

    /// @param subgraphDir The deploy repo's subgraph directory, from the project root.
    function path(string memory subgraphDir, string memory graphNetwork) internal pure returns (string memory) {
        return string.concat(subgraphDir, "/manifests/", graphNetwork, ".yaml");
    }

    /// `frameworkDir` as the manifest at `path(subgraphDir, …)` reaches it.
    function frameworkFromManifest(Vm vm, string memory subgraphDir, string memory frameworkDir)
        internal
        pure
        returns (string memory)
    {
        string memory up = "../";
        uint256 depth = vm.split(subgraphDir, "/").length;
        for (uint256 i = 0; i < depth; i++) {
            up = string.concat(up, "../");
        }
        return string.concat(up, frameworkDir);
    }

    /// The data sources naming `subgraph`.
    function dataSourcesNaming(DataSource[] memory dataSources, string memory subgraph)
        internal
        pure
        returns (DataSource[] memory)
    {
        bytes32 name = keccak256(bytes(subgraph));
        uint256 count = 0;
        for (uint256 i = 0; i < dataSources.length; i++) {
            if (keccak256(bytes(dataSources[i].subgraph)) == name) count++;
        }
        DataSource[] memory found = new DataSource[](count);
        uint256 cursor = 0;
        for (uint256 i = 0; i < dataSources.length; i++) {
            if (keccak256(bytes(dataSources[i].subgraph)) == name) found[cursor++] = dataSources[i];
        }
        return found;
    }

    /// @param frameworkDir rain.deploy's `subgraph` directory, from the project root.
    function render(
        Vm vm,
        string memory subgraphDir,
        string memory frameworkDir,
        string memory graphNetwork,
        DataSource[] memory dataSources
    ) internal view returns (string memory) {
        string memory framework = frameworkFromManifest(vm, subgraphDir, frameworkDir);
        string memory template = vm.readFile(string.concat(frameworkDir, DATA_SOURCE));
        string memory manifest = vm.replace(vm.readFile(string.concat(frameworkDir, HEADER)), FRAMEWORK_DIR, framework);
        for (uint256 i = 0; i < dataSources.length; i++) {
            string memory target = Strings.toChecksumHexString(dataSources[i].target);
            string memory dataSource = vm.replace(template, FRAMEWORK_DIR, framework);
            dataSource = vm.replace(dataSource, NAME, string.concat("Declared", target));
            dataSource = vm.replace(dataSource, NETWORK, graphNetwork);
            dataSource = vm.replace(dataSource, ADDRESS, target);
            dataSource = vm.replace(dataSource, START_BLOCK, Strings.toString(dataSources[i].startBlock));
            manifest = string.concat(manifest, dataSource);
        }
        return manifest;
    }
}
