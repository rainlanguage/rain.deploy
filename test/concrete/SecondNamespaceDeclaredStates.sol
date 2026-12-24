// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MultiChainDeclaredStates} from "./MultiChainDeclaredStates.sol";

/// `MultiChainDeclaredStates` bound to a namespace of its own.
contract SecondNamespaceDeclaredStates is MultiChainDeclaredStates {
    bytes32 public constant SECOND_NAMESPACE = keccak256("second-namespace-declared-states");

    constructor(uint256[] memory chainIds, address[] memory rootSafes) MultiChainDeclaredStates(chainIds, rootSafes) {}

    function migrationNamespace() internal pure override returns (bytes32) {
        return SECOND_NAMESPACE;
    }
}
