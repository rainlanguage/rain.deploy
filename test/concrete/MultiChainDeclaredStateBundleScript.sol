// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource} from "../../src/interface/IResourceKind.sol";
import {DeclaredStateBundleScript} from "../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState} from "../../src/lib/LibDeclaredState.sol";

/// A `DeclaredStateBundleScript` declaring one state per chain id it is given,
/// each with that chain id as its root Safe so the selected entry is visible.
contract MultiChainDeclaredStateBundleScript is DeclaredStateBundleScript {
    uint256[] internal sChainIds;

    constructor(uint256[] memory chainIds) {
        sChainIds = chainIds;
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](sChainIds.length);
        for (uint256 i = 0; i < sChainIds.length; i++) {
            states[i] = DeclaredState({
                chainId: sChainIds[i], rootSafe: address(uint160(sChainIds[i])), resources: new Resource[](0)
            });
        }
        return states;
    }

    function exposedDeclaredState() external view returns (DeclaredState memory) {
        return declaredState();
    }
}
