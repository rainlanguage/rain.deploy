// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibPreStateCheckerDeploy} from "../generated/LibPreStateCheckerDeploy.sol";

library LibPreStateChecker {
    error UnexpectedPreStateCheckerCodeHash(address checker, bytes32 expectedCodeHash, bytes32 actualCodeHash);

    /// A call to an address without code succeeds, so a guard is only authored
    /// against the address this returns.
    function deployedAddress() internal view returns (address) {
        address checker = LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS;
        bytes32 actualCodeHash = checker.codehash;
        if (actualCodeHash != LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH) {
            revert UnexpectedPreStateCheckerCodeHash(
                checker, LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH, actualCodeHash
            );
        }
        return checker;
    }
}
