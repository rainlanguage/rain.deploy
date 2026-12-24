// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource} from "../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState} from "../../src/lib/LibDeclaredState.sol";
import {DeclaredSubgraphManifestsScript} from "../../src/abstract/DeclaredSubgraphManifestsScript.sol";

contract GivenStatesDeclaredSubgraphManifestsScript is DeclaredSubgraphManifestsScript {
    string public constant SUBGRAPH_DIR = "fixture-lib/subgraph-manifests-script/subgraph";
    string public constant FRAMEWORK_DIR = "test/fixture-subgraph/framework";
    bytes32 public constant NAMESPACE = keccak256("given-states-declared-subgraph-manifests");

    uint256[] internal sChainIds;
    bytes[] internal sDataSources;

    function declare(uint256 chainId, DataSource[] memory dataSources) external {
        sChainIds.push(chainId);
        sDataSources.push(abi.encode(dataSources));
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](sChainIds.length);
        for (uint256 i = 0; i < states.length; i++) {
            states[i] = DeclaredState({
                chainId: sChainIds[i],
                rootSafe: address(0x5AFE),
                resources: new Resource[](0),
                dataSources: abi.decode(sDataSources[i], (DataSource[]))
            });
        }
        return states;
    }

    function migrationNamespace() internal pure override returns (bytes32) {
        return NAMESPACE;
    }

    function subgraphDir() internal pure override returns (string memory) {
        return SUBGRAPH_DIR;
    }

    function subgraphFrameworkDir() internal pure override returns (string memory) {
        return FRAMEWORK_DIR;
    }
}
