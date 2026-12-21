// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource, SafetyRule} from "../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../src/abstract/DeclaredStates.sol";
import {DeclaredState, ReleasedRecordRef} from "../../src/lib/LibDeclaredState.sol";

/// `DeclaredStates` declaring one state per `(chainId, rootSafe)` it is given.
contract MultiChainDeclaredStates is DeclaredStates {
    uint256[] internal sChainIds;
    address[] internal sRootSafes;

    constructor(uint256[] memory chainIds, address[] memory rootSafes) {
        sChainIds = chainIds;
        sRootSafes = rootSafes;
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](sChainIds.length);
        for (uint256 i = 0; i < sChainIds.length; i++) {
            states[i] = DeclaredState({
                chainId: sChainIds[i],
                rootSafe: sRootSafes[i],
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: new Resource[](0)
            });
        }
        return states;
    }

    function exposedDeclaredState() external view returns (DeclaredState memory) {
        return declaredState();
    }
}
