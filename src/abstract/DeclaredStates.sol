// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../lib/LibDeclaredStateBundle.sol";

/// A consumer's one binding: every chain's declaration, and the repo's line under the root authority.
abstract contract DeclaredStates {
    error NoDeclaredStateForChain(uint256 chainId);
    error DuplicateDeclaredStateForChain(uint256 chainId);

    function declaredStates() internal view virtual returns (DeclaredState[] memory);

    function migrationNamespace() internal pure virtual returns (bytes32);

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

    function declaredState() internal view returns (DeclaredState memory) {
        DeclaredState[] memory states = distinctDeclaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            if (states[i].chainId == block.chainid) return states[i];
        }
        revert NoDeclaredStateForChain(block.chainid);
    }

    /// One salt for every plan of a script, so they agree on which pending batch is the plan's own.
    function plan(Vm source, DeclaredState memory state) internal view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(
            source,
            state,
            LibDeclaredStateBundle.recordAtHead(migrationNamespace(), LibDeclaredState.expectedStateHash(state))
        );
    }
}
