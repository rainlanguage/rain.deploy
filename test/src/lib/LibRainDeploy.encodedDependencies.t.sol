// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";

struct CanonicalDependency {
    string[] networks;
    DeployDependency dependency;
}

contract LibRainDeployEncodedDependenciesTest is Test {
    function flat(CanonicalDependency[] memory deps) internal pure returns (NetworkDependency[] memory) {
        uint256 length = 0;
        for (uint256 i = 0; i < deps.length; i++) {
            length += deps[i].networks.length;
        }
        NetworkDependency[] memory out = new NetworkDependency[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < deps.length; i++) {
            for (uint256 k = 0; k < deps[i].networks.length; k++) {
                out[cursor++] = NetworkDependency(deps[i].networks[k], deps[i].dependency);
            }
        }
        return out;
    }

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

    function several() internal pure returns (CanonicalDependency[] memory) {
        CanonicalDependency[] memory deps = new CanonicalDependency[](3);
        deps[0] = CanonicalDependency({
            networks: names("arbitrum", "polygon", "base"),
            dependency: DeployDependency({deployedAddress: address(0xA), runtimeCode: hex"01"})
        });
        deps[1] = CanonicalDependency({
            networks: names("flare"),
            dependency: DeployDependency({deployedAddress: address(0xB), runtimeCode: hex"0203"})
        });
        deps[2] = CanonicalDependency({
            networks: new string[](0), dependency: DeployDependency({deployedAddress: address(0xC), runtimeCode: ""})
        });
        return deps;
    }

    function parallel(CanonicalDependency[] memory deps) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](deps.length);
        DeployDependency[] memory dependencies = new DeployDependency[](deps.length);
        for (uint256 i = 0; i < deps.length; i++) {
            networks[i] = deps[i].networks;
            dependencies[i] = deps[i].dependency;
        }
        return abi.encode(networks, dependencies);
    }

    function testEncodedDependenciesIsParallelNetworksAndDependencies() external pure {
        assertEq(LibRainDeploy.encodedDependencies(flat(several())), parallel(several()));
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
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(LibRainDeploy.encodedDependencies(flat(several())));
        assertEq(abi.encode(out), abi.encode(flat(several())));
        assertEq(out.length, 4);
        assertEq(out[2].network, "base");
        assertEq(out[3].dependency.runtimeCode, hex"0203");
    }

    function testDecodedDependenciesPairsTheParallelArraysByIndex() external pure {
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(parallel(several()));
        assertEq(abi.encode(out), abi.encode(flat(several())));
    }

    function seeded(uint256 count, uint256 seed) internal pure returns (CanonicalDependency[] memory) {
        CanonicalDependency[] memory deps = new CanonicalDependency[](bound(count, 0, 8));
        for (uint256 i = 0; i < deps.length; i++) {
            bytes32 entropy = keccak256(abi.encode(seed, i));
            string[] memory networks = new string[](uint256(entropy) % 4);
            for (uint256 j = 0; j < networks.length; j++) {
                networks[j] = vm.toString(keccak256(abi.encode(entropy, j)));
            }
            bytes memory code = new bytes(uint256(entropy >> 8) % 65);
            for (uint256 j = 0; j < code.length; j++) {
                code[j] = entropy[j % 32];
            }
            deps[i] = CanonicalDependency({
                networks: networks,
                dependency: DeployDependency({deployedAddress: address(uint160(uint256(entropy))), runtimeCode: code})
            });
        }
        return deps;
    }

    function testDependenciesRoundTrip(uint256 count, uint256 seed) external pure {
        CanonicalDependency[] memory deps = seeded(count, seed);
        bytes memory encoded = LibRainDeploy.encodedDependencies(flat(deps));
        assertEq(encoded, parallel(deps));
        assertEq(abi.encode(LibRainDeploy.decodedDependencies(encoded)), abi.encode(flat(deps)));
    }

    function externalDecodedDependencies(bytes memory encoded) external pure returns (NetworkDependency[] memory) {
        return LibRainDeploy.decodedDependencies(encoded);
    }

    function testDecodedDependenciesRevertsWithMoreNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 2, 1));
        this.externalDecodedDependencies(abi.encode(new string[][](2), new DeployDependency[](1)));
    }

    function testDecodedDependenciesRevertsWithFewerNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 1, 3));
        this.externalDecodedDependencies(abi.encode(new string[][](1), new DeployDependency[](3)));
    }

    function testDecodedDependenciesRevertsOnAnyLengthMismatch(uint256 networksLength, uint256 dependenciesLength)
        external
    {
        networksLength = bound(networksLength, 0, 8);
        dependenciesLength = bound(dependenciesLength, 0, 8);
        vm.assume(networksLength != dependenciesLength);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.DependenciesLengthMismatch.selector, networksLength, dependenciesLength
            )
        );
        this.externalDecodedDependencies(
            abi.encode(new string[][](networksLength), new DeployDependency[](dependenciesLength))
        );
    }
}
