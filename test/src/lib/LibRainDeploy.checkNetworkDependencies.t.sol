// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployCheckNetworkDependenciesTest is Test {
    function externalCheck(string memory network, NetworkDependency[] memory dependencies) external view {
        LibRainDeploy.checkNetworkDependencies(network, dependencies);
    }

    function only(string[] memory networks, address at) internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency({
            networks: networks, dependency: DeployDependency({deployedAddress: at, codeHash: keccak256(hex"00")})
        });
        return deps;
    }

    function only(string memory network, address at) internal pure returns (NetworkDependency[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = network;
        return only(networks, at);
    }

    function baseAndPolygon() internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = "base";
        networks[1] = "polygon";
        return networks;
    }

    function testOtherNetworkDependencyNotRequired() external view {
        this.externalCheck("arbitrum", only("base", address(0x1234)));
    }

    function testOwnNetworkDependencyRequired() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, "base", address(0x1234)));
        this.externalCheck("base", only("base", address(0x1234)));
    }

    function testOwnNetworkDependencyPresentPasses() external {
        vm.etch(address(0x1234), hex"00");
        this.externalCheck("base", only("base", address(0x1234)));
    }

    /// One entry listing several networks is required on each of them and on no other.
    function testMultiNetworkDependencyRequiredOnEachListedNetwork() external {
        NetworkDependency[] memory deps = only(baseAndPolygon(), address(0x1234));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, "base", address(0x1234)));
        this.externalCheck("base", deps);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, "polygon", address(0x1234)));
        this.externalCheck("polygon", deps);
        this.externalCheck("arbitrum", deps);
    }
}
