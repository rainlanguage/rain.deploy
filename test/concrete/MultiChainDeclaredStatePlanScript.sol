// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeclaredStatePlanScript} from "../../src/abstract/DeclaredStatePlanScript.sol";
import {MultiChainDeclaredStates} from "./MultiChainDeclaredStates.sol";

/// A `DeclaredStatePlanScript` bound by inheriting the declarations, writing
/// under a test fixture dir.
contract MultiChainDeclaredStatePlanScript is DeclaredStatePlanScript, MultiChainDeclaredStates {
    string public constant EXPECTED_STATE_DIR = "fixture-lib/declared-state-plan-script";

    constructor(uint256[] memory chainIds, address[] memory rootSafes) MultiChainDeclaredStates(chainIds, rootSafes) {}

    function expectedStateDir() internal pure override returns (string memory) {
        return EXPECTED_STATE_DIR;
    }
}
