// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {RainDeployBroadcast} from "../../src/abstract/RainDeployBroadcast.sol";
import {
    DeployDependency,
    DeployDeclaration,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployable} from "./MockDeployable.sol";

/// @dev The code the suite declares belongs at the Zoltu factory, which is
/// not the code that is there. Non-empty and nothing like the factory's own, so
/// the refusal can only be the comparison against the DECLARED bytes.
bytes constant MISDECLARED_DEPENDENCY_RUNTIME_CODE = hex"fd";

/// @title ChangedDependencyDeploy
/// @notice A deploy script whose suite declares the right dependency
/// ADDRESS and the wrong dependency CODE, so a broadcast that carries the
/// declared pair to `deployToNetworks` refuses and one that carries only the
/// addresses deploys.
///
/// `MissingDependencyDeploy` cannot say this. Its dependency is on no network,
/// so a `run()` that dropped the runtime code entirely still refuses it on
/// presence alone — which is exactly what `run()` used to do, projecting the
/// list down to an `address[]` before anything could read the other half.
///
/// The dependency is the Zoltu factory because it is the one address this repo
/// knows is live on every supported network: a refusal here cannot be a chain
/// that lacks the dependency. The factory's own presence-and-codehash check
/// runs first, against the library's constant, and passes — so what fails is
/// the declaration.
///
/// The suite is `MockDeployable`, which is on no supported network, so the
/// broadcast takes the deploying branch; the already-deployed branch skips the
/// dependency check by design and would say nothing about the list.
///
/// One network, so the refusal names a chain that is the whole target set
/// rather than the first of the default roster. Keyed
/// release `0_0_2` of `second-address` for the reason `StalePinDeploy` gives.
contract ChangedDependencyDeploy is RainDeployBroadcast {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        string[] memory networks = arbitrumOnly();
        LibRainDeployDeclaration.setNetworks(d, networks);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployDeclaration.addReleased(d, declaredReleased());
        LibRainDeployDeclaration.addReleased(d, moreReleased());
        d.externalDeployments = new ExternalDeployment[](1);
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: LibRainDeploy.ZOLTU_FACTORY,
            codeHash: LibRainDeploy.ZOLTU_FACTORY_CODEHASH,
            runtimeCode: LibLazyBytes.inlined(LibRainDeploy.ZOLTU_FACTORY_BYTECODE)
        });
        return d;
    }

    function declaredReleased() internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = new DeploySuite[](0);
        return suites;
    }

    function moreReleased() internal pure returns (DeploySuite[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](1);
        dependencies[0] = DeployDependency({
            deployedAddress: LibRainDeploy.ZOLTU_FACTORY, codeHash: keccak256(MISDECLARED_DEPENDENCY_RUNTIME_CODE)
        });

        DeploySuite[] memory more = new DeploySuite[](1);
        more[0] = DeploySuite({
            networks: new string[](0),
            suite: "second-address@0_0_2",
            creationCode: LibLazyBytes.inlined(type(MockDeployable).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode),
            storedBytecodeHash: keccak256(type(MockDeployable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode),
            artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
            dependencies: LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, arbitrumOnly())),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
        return more;
    }

    function arbitrumOnly() internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return networks;
    }
}
