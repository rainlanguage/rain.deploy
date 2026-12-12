// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployRequiredOnTest is Test {
    function on(string[] memory networks) internal pure returns (NetworkDependency memory) {
        return NetworkDependency({
            networks: networks, dependency: DeployDependency({deployedAddress: address(0x1234), runtimeCode: hex"00"})
        });
    }

    function three() internal pure returns (string[] memory) {
        string[] memory networks = new string[](3);
        networks[0] = "arbitrum";
        networks[1] = "base";
        networks[2] = "polygon";
        return networks;
    }

    /// Required on every listed network, whatever its position.
    function testRequiredOnEachListedNetwork() external pure {
        NetworkDependency memory dependency = on(three());
        assertTrue(LibRainDeploy.requiredOn(dependency, "arbitrum"));
        assertTrue(LibRainDeploy.requiredOn(dependency, "base"));
        assertTrue(LibRainDeploy.requiredOn(dependency, "polygon"));
    }

    /// Not required on an unlisted network, a prefix of a listed one, or one a listed one prefixes.
    function testNotRequiredOnAnUnlistedNetwork() external pure {
        NetworkDependency memory dependency = on(three());
        assertFalse(LibRainDeploy.requiredOn(dependency, "flare"));
        assertFalse(LibRainDeploy.requiredOn(dependency, "bas"));
        assertFalse(LibRainDeploy.requiredOn(dependency, "base_sepolia"));
        assertFalse(LibRainDeploy.requiredOn(dependency, ""));
    }

    /// Listing no networks requires it nowhere.
    function testNotRequiredWithNoNetworks() external pure {
        NetworkDependency memory dependency = on(new string[](0));
        assertFalse(LibRainDeploy.requiredOn(dependency, "arbitrum"));
        assertFalse(LibRainDeploy.requiredOn(dependency, ""));
    }

    /// Required exactly when some listed network equals the given one.
    function testRequiredOnIsMembership(string[] memory networks, string memory network) external pure {
        vm.assume(networks.length < 16);
        bool member = false;
        for (uint256 i = 0; i < networks.length; i++) {
            if (keccak256(bytes(networks[i])) == keccak256(bytes(network))) {
                member = true;
            }
        }
        assertEq(LibRainDeploy.requiredOn(on(networks), network), member);
    }

    /// A network drawn from the list is always required.
    function testRequiredOnAnyMember(string[] memory networks, uint256 index) external pure {
        vm.assume(networks.length > 0 && networks.length < 16);
        index = bound(index, 0, networks.length - 1);
        assertTrue(LibRainDeploy.requiredOn(on(networks), networks[index]));
    }
}
