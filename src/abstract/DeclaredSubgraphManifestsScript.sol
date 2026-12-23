// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {DataSource, DeclaredState} from "../lib/LibDeclaredState.sol";
import {LibRainDeploy} from "../lib/LibRainDeploy.sol";
import {LibSubgraphManifest} from "../lib/LibSubgraphManifest.sol";
import {DeclaredStates} from "./DeclaredStates.sol";

/// Writes the manifests of the subgraph named `subgraphName()` from the declared data sources naming it.
abstract contract DeclaredSubgraphManifestsScript is Script, DeclaredStates {
    /// The deploy repo's subgraph directory, from the project root.
    function subgraphDir() internal pure virtual returns (string memory);

    /// rain.deploy's `subgraph` directory, from the project root.
    function subgraphFrameworkDir() internal pure virtual returns (string memory);

    /// The name the deploy repo's declarations use for the subgraph these manifests build.
    function subgraphName() internal pure virtual returns (string memory);

    /// One manifest per declared chain with a data source naming `subgraphName()`; a chain with none keeps no manifest.
    function writeSubgraphManifests() public {
        DeclaredState[] memory states = distinctDeclaredStates();
        vm.createDir(string.concat(subgraphDir(), "/manifests"), true);
        for (uint256 i = 0; i < states.length; i++) {
            string memory graphNetwork = LibRainDeploy.networkOfChainId(states[i].chainId).graphNetwork;
            string memory path = LibSubgraphManifest.path(subgraphDir(), graphNetwork);
            DataSource[] memory dataSources =
                LibSubgraphManifest.dataSourcesNaming(states[i].dataSources, subgraphName());
            if (dataSources.length == 0) {
                if (vm.exists(path)) vm.removeFile(path);
                continue;
            }
            vm.writeFile(
                path, LibSubgraphManifest.render(vm, subgraphDir(), subgraphFrameworkDir(), graphNetwork, dataSources)
            );
        }
    }

    function run() external {
        writeSubgraphManifests();
    }
}
