// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource} from "../../src/interface/IResourceKind.sol";
import {DeclaredStatePlanScript} from "../../src/abstract/DeclaredStatePlanScript.sol";
import {DataSource, DeclaredState} from "../../src/lib/LibDeclaredState.sol";

/// A `DeclaredStatePlanScript` declaring exactly the states it is given,
/// writing under a test fixture dir of its own.
contract GivenStatesDeclaredStatePlanScript is DeclaredStatePlanScript {
    string public constant EXPECTED_STATE_DIR = "fixture-lib/given-states-declared-state-plan-script";
    bytes32 public constant NAMESPACE = keccak256("given-states-declared-state-plan");

    uint256[] internal sChainIds;
    address[] internal sRootSafes;
    bytes[] internal sResources;
    bytes[] internal sDataSources;

    function declare(uint256 chainId, address rootSafe, Resource[] memory resources) external {
        declareWithDataSources(chainId, rootSafe, resources, new DataSource[](0));
    }

    function declareWithDataSources(
        uint256 chainId,
        address rootSafe,
        Resource[] memory resources,
        DataSource[] memory dataSources
    ) public {
        sChainIds.push(chainId);
        sRootSafes.push(rootSafe);
        sResources.push(abi.encode(resources));
        sDataSources.push(abi.encode(dataSources));
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](sChainIds.length);
        for (uint256 i = 0; i < sChainIds.length; i++) {
            states[i] = DeclaredState({
                chainId: sChainIds[i],
                rootSafe: sRootSafes[i],
                resources: abi.decode(sResources[i], (Resource[])),
                dataSources: abi.decode(sDataSources[i], (DataSource[]))
            });
        }
        return states;
    }

    function migrationNamespace() internal pure override returns (bytes32) {
        return NAMESPACE;
    }

    function expectedStateDir() internal pure override returns (string memory) {
        return EXPECTED_STATE_DIR;
    }
}
