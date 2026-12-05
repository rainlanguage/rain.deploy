// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeployCandidate, DeploySuite} from "../abstract/RainDeploySuitesBase.sol";
import {DeployDependency} from "./LibRainDeploy.sol";

/// @title LibDeploySuiteCopy
/// @notice Copies of suites and candidates that a caller can mutate without reaching the original. Every struct and
/// array is new; every `bytes` and `string` is shared, because nothing writes into one in place. Sharing the code is
/// what keeps a declaration's memory linear in its distinct code rather than in its suites: an `abi` round trip copies
/// every dependency's runtime code into every suite that names it.
library LibDeploySuiteCopy {
    /// @param suite The suite.
    /// @return A copy of `suite`.
    function copy(DeploySuite memory suite) internal pure returns (DeploySuite memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](suite.dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            dependencies[i] = DeployDependency({
                deployedAddress: suite.dependencies[i].deployedAddress, runtimeCode: suite.dependencies[i].runtimeCode
            });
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

    /// @param candidate The candidate.
    /// @return A copy of `candidate`.
    function copy(DeployCandidate memory candidate) internal pure returns (DeployCandidate memory) {
        return DeployCandidate({snapshot: copy(candidate.snapshot), unanchorableReason: candidate.unanchorableReason});
    }

    /// @param candidates The candidates.
    /// @return A copy of each of `candidates`.
    function copy(DeployCandidate[] memory candidates) internal pure returns (DeployCandidate[] memory) {
        DeployCandidate[] memory copies = new DeployCandidate[](candidates.length);
        for (uint256 i = 0; i < candidates.length; i++) {
            copies[i] = copy(candidates[i]);
        }
        return copies;
    }
}
