// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployCheckNetworkDependenciesTest is Test {
    function externalCheck(string memory network, NetworkDependency[] memory dependencies) external view {
        LibRainDeploy.checkNetworkDependencies(network, dependencies);
    }

    function only(string memory network, address at) internal pure returns (NetworkDependency[] memory deps) {
        deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency({
            network: network, dependency: DeployDependency({deployedAddress: at, runtimeCode: hex"00"})
        });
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
}
