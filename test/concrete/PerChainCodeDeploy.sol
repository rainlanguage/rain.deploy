// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../test/lib/LibEncodableDeploySuite.sol";
import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {PerChainCodeDeploySuites} from "../abstract/PerChainCodeDeploySuites.sol";
import {LibMockCreate2Mechanism} from "../lib/LibMockCreate2Mechanism.sol";

/// @title PerChainCodeDeploy
/// @notice Broadcasts `PER_CHAIN_CODE_SUITE` as its release, deploying each chain's own data and expecting each
/// chain's own code.
contract PerChainCodeDeploy is PerChainCodeDeploySuites, ExternalDeployBroadcast {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perChainCodeNetworks());
        LibMockCreate2Mechanism.extend(d);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = perChainCodeSuite(perChainCodeChainIds());
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    function deployStepData(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes memory)
    {
        return isPerChainCode(suite) ? perChainDeployStepData(suite, chainId) : super.deployStepData(d, suite, chainId);
    }

    function deployedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (address)
    {
        return
            isPerChainCode(suite) ? perChainDeployedAddress(suite, chainId) : super.deployedAddress(d, suite, chainId);
    }

    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes32)
    {
        return isPerChainCode(suite)
            ? perChainExpectedBytecodeHash(chainId)
            : super.expectedBytecodeHash(d, suite, chainId);
    }

    function externalPerChainCodeSuite() external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(perChainCodeSuite(perChainCodeChainIds()));
    }

    function externalPerChainBeacon(uint256 chainId) external pure returns (address) {
        return perChainBeacon(chainId);
    }

    function externalPerChainLandingAddress(uint256 chainId) external view returns (address) {
        return perChainLandingAddress(perChainCodeSuite(perChainCodeChainIds()), chainId);
    }

    function externalPerChainCodeNetworks() external pure returns (string[] memory) {
        return perChainCodeNetworks();
    }

    function externalPerChainCodeChainIds() external pure returns (uint256[] memory) {
        return perChainCodeChainIds();
    }
}
