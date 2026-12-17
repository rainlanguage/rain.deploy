// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";
import {RainDeployBroadcast} from "../../src/abstract/RainDeployBroadcast.sol";
import {ExternalDeploySuites} from "./ExternalDeploySuites.sol";
import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, NetworkDeploys, SupportedNetwork} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {MockOriginOwned} from "../concrete/MockOriginOwned.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";

/// @title ExternalDeployBroadcast
/// @notice `RainDeployBroadcast`'s internals, exposed externally beside `ExternalDeploySuites`.
abstract contract ExternalDeployBroadcast is ExternalDeploySuites, RainDeployBroadcast {
    /// @return The networks a broadcast would go to.
    function externalDeployNetworks() external view returns (string[] memory) {
        return declaration().deployNetworks;
    }

    function externalNetworkDeploys(EncodableDeploySuite memory encodedSuite, string[] memory networks)
        external
        view
        returns (NetworkDeploys memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return networkDeploys(declaration(), suite, LibRainDeploy.declaredNetworkConfigs(networks));
    }

    /// @param encodedSuite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        DeploySuite memory suite = encodedSuite.lazy();
        return broadcastSuite(declaration(), suite, networks, deployerPrivateKey);
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param encodedSuite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(
        Vm forkVm,
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        DeploySuite memory suite = encodedSuite.lazy();
        return broadcastSuite(declaration(), forkVm, suite, networks, deployerPrivateKey);
    }

    /// `broadcastSuite` over `declaration()` with `suite` added to its released suites.
    /// @param forkVm The Vm to fork and broadcast with.
    /// @param encodedSuite The suite to declare and broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalDeclareAndBroadcastSuite(
        Vm forkVm,
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declaration();
        DeploySuite[] memory declared = new DeploySuite[](1);
        declared[0] = suite;
        LibRainDeployDeclaration.addReleased(d, declared);
        return broadcastSuite(d, forkVm, suite, networks, deployerPrivateKey);
    }

    /// `checkSeatsNoDeployKey` on a fresh fork of each of `networks`.
    /// @param forkVm The Vm to fork with.
    /// @param encodedSuite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    function externalCheckSeatsNoDeployKey(
        Vm forkVm,
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        address deployer
    ) external {
        DeploySuite memory suite = encodedSuite.lazy();
        checkSeatsNoDeployKey(
            declaration(),
            forkVm,
            suite,
            LibRainDeploy.declaredNetworkConfigs(networks),
            LibRainDeploy.createForks(forkVm, networks),
            deployer
        );
    }

    /// @param forkVm The Vm to fork with.
    /// @param encodedSuite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    /// @return The origin of a contract this deploy creates once the check returns.
    function externalCheckSeatsNoDeployKeyThenOrigin(
        Vm forkVm,
        EncodableDeploySuite memory encodedSuite,
        string[] memory networks,
        address deployer
    ) external returns (address) {
        DeploySuite memory suite = encodedSuite.lazy();
        checkSeatsNoDeployKey(
            declaration(),
            forkVm,
            suite,
            LibRainDeploy.declaredNetworkConfigs(networks),
            LibRainDeploy.createForks(forkVm, networks),
            deployer
        );
        return new MockOriginOwned().owner();
    }

    /// `preDeployCheck` under an empty declaration.
    /// @param encodedSuite The suite about to be deployed.
    /// @param network The network.
    function externalPreDeployCheck(EncodableDeploySuite memory encodedSuite, SupportedNetwork memory network)
        external
    {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d;
        preDeployCheck(d, suite, network);
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @param encodedFrozen The release with its recorded networks.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalDeployAndBroadcast(
        Vm forkVm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        EncodableDeploySuite memory encodedFrozen
    ) external returns (address[] memory, uint256[] memory) {
        DeploySuite memory frozen = encodedFrozen.lazy();
        return deployAndBroadcast(declaration(), forkVm, networks, deployerPrivateKey, frozen);
    }
}
