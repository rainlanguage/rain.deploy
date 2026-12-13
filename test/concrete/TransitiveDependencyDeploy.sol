// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../test/lib/LibEncodableDeploySuite.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {TransitiveDependencyDeploySuites} from "../abstract/TransitiveDependencyDeploySuites.sol";

contract TransitiveDependencyDeploy is TransitiveDependencyDeploySuites, ExternalDeployBroadcast {
    function externalDependentSuite() external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(declaredDependentSuite());
    }

    function externalSiblingSuite() external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(siblingSuite());
    }

    function declaredSuites(DeployDeclaration memory d) internal pure returns (bytes memory) {
        return abi.encode(LibEncodableDeploySuite.encodable(d.released));
    }

    /// @return The declaration's released suites, encoded before and after `deployAndBroadcast`.
    function externalDeclaredSuitesAroundDeployAndBroadcast(
        Vm forkVm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        EncodableDeploySuite memory encodedFrozen
    ) external returns (bytes memory, bytes memory) {
        DeploySuite memory frozen = encodedFrozen.lazy();
        DeployDeclaration memory d = declaration();
        bytes memory declared = declaredSuites(d);
        deployAndBroadcast(d, forkVm, networks, deployerPrivateKey, frozen);
        return (declared, declaredSuites(d));
    }

    /// @return The declaration's released suites, encoded before and after `checkSeatsNoDeployKey`.
    function externalDeclaredSuitesAroundCheckSeatsNoDeployKey(
        Vm forkVm,
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        address deployer
    ) external returns (bytes memory, bytes memory) {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declaration();
        bytes memory declared = declaredSuites(d);
        checkSeatsNoDeployKey(
            d,
            forkVm,
            suite,
            LibRainDeploy.declaredNetworkConfigs(networks),
            LibRainDeploy.createForks(forkVm, networks),
            deployer
        );
        return (declared, declaredSuites(d));
    }
}
