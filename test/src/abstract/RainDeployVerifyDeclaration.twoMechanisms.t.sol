// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyDeclaration} from "../../../src/abstract/RainDeployVerifyDeclaration.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {TwoMechanismDeploySuites} from "../../abstract/TwoMechanismDeploySuites.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {LibMockSaltMechanism} from "../../lib/LibMockSaltMechanism.sol";

/// @title RainDeployVerifyDeclarationTwoMechanismsTest
/// @notice The declaration group runs over a declaration of two non-Zoltu mechanisms with no mechanism override.
contract RainDeployVerifyDeclarationTwoMechanismsTest is TwoMechanismDeploySuites, RainDeployVerifyDeclaration {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibMockSaltMechanism.extend(d);
        LibMockCreate2Mechanism.extend(d);
        addTwoMechanismSuites(d);
        d.dispatchWorkflow = "test/fixture-dispatch/two-mechanisms.yaml";
        return d;
    }
}
