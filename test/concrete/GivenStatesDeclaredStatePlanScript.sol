// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeclaredStatePlanScript} from "../../src/abstract/DeclaredStatePlanScript.sol";
import {DeclaredState} from "../../src/lib/LibDeclaredState.sol";

/// A `DeclaredStatePlanScript` declaring exactly the states it is given,
/// writing under a test fixture dir of its own.
contract GivenStatesDeclaredStatePlanScript is DeclaredStatePlanScript {
    string public constant EXPECTED_STATE_DIR = "fixture-lib/given-states-declared-state-plan-script";

    bytes internal sStates;

    constructor(DeclaredState[] memory states) {
        sStates = abi.encode(states);
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        return abi.decode(sStates, (DeclaredState[]));
    }

    function expectedStateDir() internal pure override returns (string memory) {
        return EXPECTED_STATE_DIR;
    }
}
