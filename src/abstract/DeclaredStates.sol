// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeclaredState} from "../lib/LibDeclaredState.sol";

/// A consumer's one binding: every chain's declaration.
abstract contract DeclaredStates {
    error NoDeclaredStateForChain(uint256 chainId);
    error DuplicateDeclaredStateForChain(uint256 chainId);

    function declaredStates() internal view virtual returns (DeclaredState[] memory);

    function distinctDeclaredStates() internal view returns (DeclaredState[] memory) {
        DeclaredState[] memory states = declaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                if (states[i].chainId == states[j].chainId) {
                    revert DuplicateDeclaredStateForChain(states[i].chainId);
                }
            }
        }
        return states;
    }

    function declaredState() internal view virtual returns (DeclaredState memory) {
        DeclaredState[] memory states = distinctDeclaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            if (states[i].chainId == block.chainid) return states[i];
        }
        revert NoDeclaredStateForChain(block.chainid);
    }
}
