// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeploySuite} from "../abstract/RainDeploySuitesBase.sol";

/// @title LibDeploySuiteCopy
/// @notice Copies of suites that a caller can mutate without reaching the original. The suite and its
/// `networks` array are new; every `string` and lazy field is shared, because nothing writes into one in place.
library LibDeploySuiteCopy {
    /// @param suite The suite.
    /// @return A copy of `suite`.
    function copy(DeploySuite memory suite) internal pure returns (DeploySuite memory) {
        string[] memory networks = new string[](suite.networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            networks[i] = suite.networks[i];
        }
        return DeploySuite({
            suite: suite.suite,
            creationCode: suite.creationCode,
            storedDeployedAddress: suite.storedDeployedAddress,
            storedBytecodeHash: suite.storedBytecodeHash,
            storedRuntimeCode: suite.storedRuntimeCode,
            artifactPath: suite.artifactPath,
            dependencies: suite.dependencies,
            mechanismData: suite.mechanismData,
            networks: networks,
            describedByMeta: suite.describedByMeta
        });
    }
}
