// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Resource} from "../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../src/abstract/DeclaredStates.sol";
import {DataSource, DeclaredState, DeclaredStatePlan} from "../../src/lib/LibDeclaredState.sol";

/// `DeclaredStates` declaring one state per `(chainId, rootSafe)` it is given.
contract MultiChainDeclaredStates is DeclaredStates {
    uint256[] internal sChainIds;
    address[] internal sRootSafes;
    bytes32 public constant NAMESPACE = keccak256("multi-chain-declared-states");

    mapping(uint256 index => bytes resources) internal sResources;

    constructor(uint256[] memory chainIds, address[] memory rootSafes) {
        sChainIds = chainIds;
        sRootSafes = rootSafes;
    }

    function setResources(uint256 index, Resource[] memory resources) external {
        sResources[index] = abi.encode(resources);
    }

    function resourcesOf(uint256 index) internal view returns (Resource[] memory) {
        bytes memory encoded = sResources[index];
        if (encoded.length == 0) return new Resource[](0);
        return abi.decode(encoded, (Resource[]));
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](sChainIds.length);
        for (uint256 i = 0; i < sChainIds.length; i++) {
            states[i] = DeclaredState({
                chainId: sChainIds[i],
                rootSafe: sRootSafes[i],
                resources: resourcesOf(i),
                dataSources: new DataSource[](0)
            });
        }
        return states;
    }

    function migrationNamespace() internal pure virtual override returns (bytes32) {
        return NAMESPACE;
    }

    function exposedDeclaredState() external view returns (DeclaredState memory) {
        return declaredState();
    }

    function exposedPlan(Vm source, DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return plan(source, state);
    }
}
