// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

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

    function externalNetworkDeploys(DeploySuite memory suite, string[] memory networks)
        external
        view
        returns (NetworkDeploys memory)
    {
        return networkDeploys(declaration(), suite, LibRainDeploy.declaredNetworkConfigs(networks));
    }

    /// @param suite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(DeploySuite memory suite, string[] memory networks, uint256 deployerPrivateKey)
        external
        returns (address[] memory, uint256[] memory)
    {
        return broadcastSuite(declaration(), suite, networks, deployerPrivateKey);
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param suite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(
        Vm forkVm,
        DeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        return broadcastSuite(declaration(), forkVm, suite, networks, deployerPrivateKey);
    }

    /// `broadcastSuite` over `declaration()` with `suite` added to its released suites.
    /// @param forkVm The Vm to fork and broadcast with.
    /// @param suite The suite to declare and broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalDeclareAndBroadcastSuite(
        Vm forkVm,
        DeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        DeployDeclaration memory d = declaration();
        DeploySuite[] memory declared = new DeploySuite[](1);
        declared[0] = suite;
        LibRainDeployDeclaration.addReleased(d, declared);
        return broadcastSuite(d, forkVm, suite, networks, deployerPrivateKey);
    }

    /// `checkSeatsNoDeployKey` on a fresh fork of each of `networks`.
    /// @param forkVm The Vm to fork with.
    /// @param suite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    function externalCheckSeatsNoDeployKey(
        Vm forkVm,
        DeploySuite memory suite,
        string[] memory networks,
        address deployer
    ) external {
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
    /// @param suite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    /// @return The origin of a contract this deploy creates once the check returns.
    function externalCheckSeatsNoDeployKeyThenOrigin(
        Vm forkVm,
        DeploySuite memory suite,
        string[] memory networks,
        address deployer
    ) external returns (address) {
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
    /// @param suite The suite about to be deployed.
    /// @param network The network.
    function externalPreDeployCheck(DeploySuite memory suite, SupportedNetwork memory network) external {
        DeployDeclaration memory d;
        preDeployCheck(d, suite, network);
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @param frozen The release with its recorded networks.
    /// @param declared The suite as declared.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalDeployAndBroadcast(
        Vm forkVm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        DeploySuite memory frozen,
        DeploySuite memory declared
    ) external returns (address[] memory, uint256[] memory) {
        return deployAndBroadcast(declaration(), forkVm, networks, deployerPrivateKey, frozen, declared);
    }
}
