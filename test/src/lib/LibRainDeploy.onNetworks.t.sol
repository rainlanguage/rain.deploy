// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployOnNetworksTest is Test {
    function externalCheck(string memory network, NetworkDependency[] memory dependencies) external view {
        LibRainDeploy.checkNetworkDependencies(network, dependencies);
    }

    /// A frozen record's `DEPENDENCIES` constant, as a record cut before `NETWORK_DEPENDENCIES` holds it.
    function frozenDependencies() internal pure returns (bytes memory) {
        DeployDependency[] memory deps = new DeployDependency[](2);
        deps[0] = DeployDependency({deployedAddress: address(0x1234), runtimeCode: hex"00"});
        deps[1] = DeployDependency({deployedAddress: address(0x5678), runtimeCode: hex"01"});
        return abi.encode(deps);
    }

    function arbitrumAndPolygon() internal pure returns (string[] memory networks) {
        networks = new string[](2);
        networks[0] = "arbitrum";
        networks[1] = "polygon";
    }

    /// The expression a released lib emits for a record without `NETWORK_DEPENDENCIES`.
    function released(string[] memory networks) internal pure returns (NetworkDependency[] memory) {
        return LibRainDeploy.onNetworks(frozenDependencies(), networks);
    }

    /// An old record's dependencies hold on no network outside those `releasedSuites` was passed.
    function testOldRecordDependenciesNotRequiredOffTheGivenNetworks() external view {
        NetworkDependency[] memory deps = released(arbitrumAndPolygon());
        this.externalCheck("base", deps);
        this.externalCheck("flare", deps);
    }

    /// An old record's dependencies hold on each network `releasedSuites` was passed.
    function testOldRecordDependenciesRequiredOnEachGivenNetwork() external {
        NetworkDependency[] memory deps = released(arbitrumAndPolygon());
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, "arbitrum", address(0x1234)));
        this.externalCheck("arbitrum", deps);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, "polygon", address(0x1234)));
        this.externalCheck("polygon", deps);
    }

    /// With no networks passed, an old record requires nothing anywhere.
    function testOldRecordDependenciesNotRequiredWithNoNetworks() external view {
        NetworkDependency[] memory deps = released(new string[](0));
        assertEq(deps.length, 2);
        assertEq(deps[0].networks.length, 0);
        assertEq(deps[1].networks.length, 0);
        this.externalCheck("arbitrum", deps);
    }

    /// One entry per dependency, in order, each listing exactly the given networks.
    function testOnNetworksIsOneEntryPerDependency(DeployDependency[] memory dependencies, string[] memory networks)
        external
        pure
    {
        vm.assume(dependencies.length < 16 && networks.length < 16);
        NetworkDependency[] memory out = LibRainDeploy.onNetworks(dependencies, networks);
        assertEq(out.length, dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            assertEq(out[i].networks, networks);
            assertEq(abi.encode(out[i].dependency), abi.encode(dependencies[i]));
        }
    }

    /// The encoded overload decodes and gives one entry per dependency on all the given networks.
    function testOnNetworksEncodedIsOneEntryPerDependency() external pure {
        NetworkDependency[] memory out = released(arbitrumAndPolygon());
        assertEq(out.length, 2);
        assertEq(out[0].networks, arbitrumAndPolygon());
        assertEq(out[1].networks, arbitrumAndPolygon());
        assertEq(out[0].dependency.deployedAddress, address(0x1234));
        assertEq(out[0].dependency.runtimeCode, hex"00");
        assertEq(out[1].dependency.deployedAddress, address(0x5678));
        assertEq(out[1].dependency.runtimeCode, hex"01");
    }
}
