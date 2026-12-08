// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {BuildScript, GeneratedContract} from "../../src/abstract/BuildScript.sol";
import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExternalDeploySuites} from "../abstract/ExternalDeploySuites.sol";
import {TwoMechanismDeploySuites} from "../abstract/TwoMechanismDeploySuites.sol";
import {LibMockCreate2Mechanism} from "../lib/LibMockCreate2Mechanism.sol";
import {LibMockSaltMechanism} from "../lib/LibMockSaltMechanism.sol";

contract TwoMechanismBuildScriptHarness is TwoMechanismDeploySuites, ExternalDeploySuites, BuildScript {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibMockSaltMechanism.extend(d);
        LibMockCreate2Mechanism.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        addTwoMechanismCandidates(d);
        return d;
    }

    function generated(string memory contractName, DeploySuite memory suite)
        internal
        pure
        returns (GeneratedContract memory)
    {
        return GeneratedContract({
            contractName: contractName,
            constantPrefix: "",
            suite: suite.suite,
            artifactPath: suite.artifactPath,
            dependencies: suite.dependencies,
            mechanismData: suite.mechanismData,
            unanchorableReason: ""
        });
    }

    function generatedContracts(DeployDeclaration memory) internal pure override returns (GeneratedContract[] memory) {
        GeneratedContract[] memory contracts = new GeneratedContract[](2);
        contracts[0] = generated("MockDeployable", create2Candidate());
        contracts[1] = generated("MockDeployableV2", saltCandidate());
        return contracts;
    }

    function regenerateSnapshots() internal override {}
}
