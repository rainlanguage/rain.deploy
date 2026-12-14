// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {LibBeaconTest} from "../lib/LibBeaconTest.sol";
import {MockDeployable} from "../concrete/MockDeployable.sol";
import {MockDependencyReader, READ_DEPENDENCY} from "../concrete/MockDependencyReader.sol";
import {MockDependencyReaderCaller} from "../concrete/MockDependencyReaderCaller.sol";

abstract contract TransitiveDependencyDeploySuites is RainDeploySuitesBase {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        DeploySuite[] memory released = new DeploySuite[](2);
        released[0] = siblingSuite();
        released[1] = dependentSuite();
        LibRainDeployDeclaration.addReleased(d, released);
        d.externalDeployments = new ExternalDeployment[](1);
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: READ_DEPENDENCY,
            codeHash: keccak256(type(MockDeployable).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode)
        });
        return d;
    }

    function siblingSuite() internal pure returns (DeploySuite memory) {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "sibling@0_0_1",
            type(MockDependencyReader).creationCode,
            type(MockDependencyReader).runtimeCode,
            "test/concrete/MockDependencyReader.sol:MockDependencyReader"
        );
        DeployDependency[] memory deps = new DeployDependency[](1);
        deps[0] =
            DeployDependency({deployedAddress: READ_DEPENDENCY, codeHash: keccak256(type(MockDeployable).runtimeCode)});
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(deps, LibRainDeploy.supportedNetworks()));
        return suite;
    }

    function dependentSuite() internal pure returns (DeploySuite memory) {
        address sibling = siblingSuite().storedDeployedAddress;
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "dependent",
            abi.encodePacked(type(MockDependencyReaderCaller).creationCode, abi.encode(sibling)),
            type(MockDependencyReaderCaller).runtimeCode,
            "test/concrete/MockDependencyReaderCaller.sol:MockDependencyReaderCaller"
        );
        DeployDependency[] memory deps = new DeployDependency[](1);
        deps[0] =
            DeployDependency({deployedAddress: sibling, codeHash: keccak256(type(MockDependencyReader).runtimeCode)});
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(deps, LibRainDeploy.supportedNetworks()));
        return suite;
    }

    function declaredDependentSuite() internal view returns (DeploySuite memory) {
        return declaration().released[1];
    }
}
