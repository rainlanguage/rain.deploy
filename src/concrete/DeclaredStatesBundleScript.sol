// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeclaredStateBundleScript} from "../abstract/DeclaredStateBundleScript.sol";
import {DeclaredState} from "../lib/LibDeclaredState.sol";

/// The bundle script over the declared states it is constructed with.
contract DeclaredStatesBundleScript is DeclaredStateBundleScript {
    bytes internal sStates;

    constructor(DeclaredState[] memory states) {
        sStates = abi.encode(states);
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        return abi.decode(sStates, (DeclaredState[]));
    }
}
