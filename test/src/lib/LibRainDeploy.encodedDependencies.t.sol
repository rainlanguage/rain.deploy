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
            dependency: DeployDependency({deployedAddress: address(0xA), codeHash: keccak256(hex"01")})
        });
        deps[1] = NetworkDependency({
            networks: names("flare"),
            dependency: DeployDependency({deployedAddress: address(0xB), codeHash: keccak256(hex"0203")})
        });
        deps[2] = NetworkDependency({
            networks: new string[](0),
            dependency: DeployDependency({deployedAddress: address(0xC), codeHash: keccak256("")})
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

    function seeded(uint256 count, uint256 seed) internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory deps = new NetworkDependency[](bound(count, 0, 8));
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
            deps[i] = NetworkDependency({
                networks: networks,
                dependency: DeployDependency({
                    deployedAddress: address(uint160(uint256(entropy))), codeHash: keccak256(code)
                })
            });
        }
        return deps;
    }

    function testDependenciesRoundTrip(uint256 count, uint256 seed) external pure {
        NetworkDependency[] memory deps = seeded(count, seed);
        bytes memory encoded = LibRainDeploy.encodedDependencies(deps);
        assertEq(encoded, parallel(deps));
        assertEq(abi.encode(LibRainDeploy.decodedDependencies(encoded)), abi.encode(deps));
    }

    function externalDecodedDependencies(bytes memory encoded) external pure {
        LibRainDeploy.decodedDependencies(encoded);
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

    function expectMalformed(bytes memory encoded) internal {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesMalformed.selector));
        this.externalDecodedDependencies(encoded);
    }

    function setWord(bytes memory encoded, uint256 at, uint256 value) internal pure returns (bytes memory) {
        assembly ("memory-safe") {
            mstore(add(add(encoded, 0x20), at), value)
        }
        return encoded;
    }

    /// The in-place decoder reads exactly what `abi.decode` reads, field for field.
    function testDecodedDependenciesMatchesAbiDecode(uint256 count, uint256 seed) external pure {
        bytes memory encoded = parallel(seeded(count, seed));
        (string[][] memory networks, DeployDependency[] memory dependencies) =
            abi.decode(encoded, (string[][], DeployDependency[]));
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(encoded);
        assertEq(out.length, dependencies.length);
        for (uint256 i = 0; i < out.length; i++) {
            assertEq(abi.encode(out[i].networks), abi.encode(networks[i]));
            assertEq(out[i].dependency.deployedAddress, dependencies[i].deployedAddress);
            assertEq(out[i].dependency.runtimeCode, dependencies[i].runtimeCode);
        }
    }

    function testDecodedDependenciesRevertsShorterThanItsHead() external {
        expectMalformed(hex"");
        expectMalformed(new bytes(0x3f));
    }

    function testDecodedDependenciesRevertsOnAHeadOffsetPastTheEnd() external {
        bytes memory encoded = parallel(several());
        expectMalformed(setWord(bytes.concat(encoded), 0, encoded.length));
        expectMalformed(setWord(bytes.concat(encoded), 0x20, type(uint256).max));
    }

    function testDecodedDependenciesRevertsOnACountPastTheEnd() external {
        bytes memory encoded = abi.encode(new string[][](0), new DeployDependency[](0));
        uint256 huge = type(uint256).max / 0x20;
        expectMalformed(setWord(setWord(bytes.concat(encoded), 0x40, huge), 0x60, huge));
    }

    function testDecodedDependenciesRevertsOnAnAddressWiderThan160Bits() external {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(new string[](0), DeployDependency(address(0xA), hex"01"));
        bytes memory encoded = parallel(deps);
        uint256 at = locate(encoded, uint256(0xA));
        expectMalformed(setWord(encoded, at, uint256(1) << 160 | 0xA));
    }

    function testDecodedDependenciesRevertsOnRuntimeCodeLongerThanTheEncoding() external {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(new string[](0), DeployDependency(address(0xA), hex"0102"));
        bytes memory encoded = parallel(deps);
        uint256 at = locate(encoded, 2);
        bytes32 code = hex"0102";
        assertEq(slice(encoded, at + 0x20), code);
        expectMalformed(setWord(encoded, at, encoded.length));
    }

    function testDecodedDependenciesRevertsOnANetworkNameLongerThanTheEncoding() external {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(names("zz"), DeployDependency(address(0xA), ""));
        bytes memory encoded = parallel(deps);
        uint256 at = locate(encoded, 2);
        bytes32 name = "zz";
        assertEq(slice(encoded, at + 0x20), name);
        expectMalformed(setWord(encoded, at, encoded.length));
    }

    /// The offset of the first word of `encoded` equal to `value`.
    function locate(bytes memory encoded, uint256 value) internal pure returns (uint256) {
        for (uint256 at = 0; at + 0x20 <= encoded.length; at += 0x20) {
            if (uint256(bytes32(slice(encoded, at))) == value) {
                return at;
            }
        }
        revert("not found");
    }

    function slice(bytes memory encoded, uint256 at) internal pure returns (bytes32 word) {
        assembly ("memory-safe") {
            word := mload(add(add(encoded, 0x20), at))
        }
    }
}
