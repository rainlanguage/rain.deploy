// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeploySuite} from "../abstract/RainDeploySuitesBase.sol";
import {DeployDependency, NetworkDependency} from "./LibRainDeploy.sol";

/// @title LibDeploySuiteCopy
/// @notice Copies of suites that a caller can mutate without reaching the original. Every struct and
/// array is new; every `bytes` and `string` is shared, because nothing writes into one in place. Sharing the code is
/// what keeps a declaration's memory linear in its distinct code rather than in its suites: an `abi` round trip copies
/// every dependency's runtime code into every suite that names it.
library LibDeploySuiteCopy {
    /// @param suite The suite.
    /// @return A copy of `suite`.
    function copy(DeploySuite memory suite) internal pure returns (DeploySuite memory) {
        NetworkDependency[] memory dependencies = new NetworkDependency[](suite.dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            DeployDependency memory dependency = suite.dependencies[i].dependency;
            string[] memory depNetworks = new string[](suite.dependencies[i].networks.length);
            for (uint256 k = 0; k < depNetworks.length; k++) {
                depNetworks[k] = suite.dependencies[i].networks[k];
            }
            dependencies[i] =
                NetworkDependency(depNetworks, DeployDependency(dependency.deployedAddress, dependency.runtimeCode));
        }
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
            dependencies: dependencies,
            mechanismData: suite.mechanismData,
            networks: networks,
            describedByMeta: suite.describedByMeta
        });
    }
}
