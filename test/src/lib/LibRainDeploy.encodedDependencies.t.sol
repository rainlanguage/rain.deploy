// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployEncodedDependenciesTest is Test {
    function names(string memory a) internal pure returns (string[] memory) {
        string[] memory out = new string[](1);
        out[0] = a;
        return out;
    }

    function names(string memory a, string memory b, string memory c) internal pure returns (string[] memory) {
        string[] memory out = new string[](3);
        out[0] = a;
        out[1] = b;
        out[2] = c;
        return out;
    }

    function several() internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory deps = new NetworkDependency[](3);
        deps[0] = NetworkDependency({
            networks: names("arbitrum", "polygon", "base"),
            dependency: DeployDependency({deployedAddress: address(0xA), runtimeCode: hex"01"})
        });
        deps[1] = NetworkDependency({
            networks: names("flare"),
            dependency: DeployDependency({deployedAddress: address(0xB), runtimeCode: hex"0203"})
        });
        deps[2] = NetworkDependency({
            networks: new string[](0), dependency: DeployDependency({deployedAddress: address(0xC), runtimeCode: ""})
        });
        return deps;
    }

    function parallel(NetworkDependency[] memory deps) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](deps.length);
        DeployDependency[] memory dependencies = new DeployDependency[](deps.length);
        for (uint256 i = 0; i < deps.length; i++) {
            networks[i] = deps[i].networks;
            dependencies[i] = deps[i].dependency;
        }
        return abi.encode(networks, dependencies);
    }

    function testEncodedDependenciesIsParallelNetworksAndDependencies() external pure {
        assertEq(LibRainDeploy.encodedDependencies(several()), parallel(several()));
        assertEq(
            LibRainDeploy.encodedDependencies(new NetworkDependency[](0)),
            abi.encode(new string[][](0), new DeployDependency[](0))
        );
    }

    function testEmptyDependenciesRoundTrip() external pure {
        assertEq(
            LibRainDeploy.decodedDependencies(LibRainDeploy.encodedDependencies(new NetworkDependency[](0))).length, 0
        );
    }

    function testSeveralDependenciesOnSeveralNetworksRoundTrip() external pure {
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(LibRainDeploy.encodedDependencies(several()));
        assertEq(abi.encode(out), abi.encode(several()));
        assertEq(out.length, 3);
        assertEq(out[0].networks.length, 3);
        assertEq(out[0].networks[2], "base");
        assertEq(out[1].dependency.runtimeCode, hex"0203");
        assertEq(out[2].networks.length, 0);
        assertEq(out[2].dependency.deployedAddress, address(0xC));
    }

    function testDecodedDependenciesPairsTheParallelArraysByIndex() external pure {
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(parallel(several()));
        assertEq(abi.encode(out), abi.encode(several()));
    }

    function testDependenciesRoundTrip(address[] memory addresses, bytes[] memory codes, string[][] memory networks)
        external
        pure
    {
        uint256 length = addresses.length;
        if (codes.length < length) length = codes.length;
        if (networks.length < length) length = networks.length;
        NetworkDependency[] memory deps = new NetworkDependency[](length);
        for (uint256 i = 0; i < length; i++) {
            deps[i] = NetworkDependency({
                networks: networks[i],
                dependency: DeployDependency({deployedAddress: addresses[i], runtimeCode: codes[i]})
            });
        }
        bytes memory encoded = LibRainDeploy.encodedDependencies(deps);
        assertEq(encoded, parallel(deps));
        assertEq(abi.encode(LibRainDeploy.decodedDependencies(encoded)), abi.encode(deps));
    }
}
