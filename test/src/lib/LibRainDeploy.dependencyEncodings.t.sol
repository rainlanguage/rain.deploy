// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    LibRainDeploy,
    DeployDependency,
    EncodedDeployDependency,
    NetworkDependency
} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployDependencyEncodingsTest is Test {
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

    function severalCodes() internal pure returns (bytes[] memory) {
        bytes[] memory codes = new bytes[](3);
        codes[0] = hex"01";
        codes[1] = hex"0203";
        codes[2] = hex"04";
        return codes;
    }

    function several() internal pure returns (NetworkDependency[] memory) {
        bytes[] memory codes = severalCodes();
        NetworkDependency[] memory deps = new NetworkDependency[](3);
        deps[0] = NetworkDependency({
            networks: names("arbitrum", "polygon", "base"),
            dependency: DeployDependency({deployedAddress: address(0xA0), codeHash: keccak256(codes[0])})
        });
        deps[1] = NetworkDependency({
            networks: names("flare"),
            dependency: DeployDependency({deployedAddress: address(0xB0), codeHash: keccak256(codes[1])})
        });
        deps[2] = NetworkDependency({
            networks: new string[](0),
            dependency: DeployDependency({deployedAddress: address(0xC0), codeHash: keccak256(codes[2])})
        });
        return deps;
    }

    /// The `DEPENDENCIES` encoding: parallel networks and `EncodedDeployDependency[]` carrying each code.
    function parallel(NetworkDependency[] memory deps, bytes[] memory codes) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](deps.length);
        EncodedDeployDependency[] memory dependencies = new EncodedDeployDependency[](deps.length);
        for (uint256 i = 0; i < deps.length; i++) {
            networks[i] = deps[i].networks;
            dependencies[i] = EncodedDeployDependency(deps[i].dependency.deployedAddress, codes[i]);
        }
        return abi.encode(networks, dependencies);
    }

    /// The `DEPENDENCY_HASHES` encoding: parallel networks and `DeployDependency[]`.
    function parallelHashes(NetworkDependency[] memory deps) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](deps.length);
        DeployDependency[] memory dependencies = new DeployDependency[](deps.length);
        for (uint256 i = 0; i < deps.length; i++) {
            networks[i] = deps[i].networks;
            dependencies[i] = deps[i].dependency;
        }
        return abi.encode(networks, dependencies);
    }

    function only(address deployedAddress, bytes memory code) internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(new string[](0), DeployDependency(deployedAddress, keccak256(code)));
        return deps;
    }

    function onlyCode(bytes memory code) internal pure returns (bytes[] memory) {
        bytes[] memory codes = new bytes[](1);
        codes[0] = code;
        return codes;
    }

    function seeded(uint256 count, uint256 seed) internal pure returns (NetworkDependency[] memory, bytes[] memory) {
        NetworkDependency[] memory deps = new NetworkDependency[](bound(count, 0, 8));
        bytes[] memory codes = new bytes[](deps.length);
        for (uint256 i = 0; i < deps.length; i++) {
            bytes32 entropy = keccak256(abi.encode(seed, i));
            string[] memory networks = new string[](uint256(entropy) % 4);
            for (uint256 j = 0; j < networks.length; j++) {
                networks[j] = vm.toString(keccak256(abi.encode(entropy, j)));
            }
            bytes memory code = new bytes(1 + uint256(entropy >> 8) % 64);
            for (uint256 j = 0; j < code.length; j++) {
                code[j] = entropy[j % 32];
            }
            codes[i] = code;
            deps[i] = NetworkDependency({
                networks: networks,
                dependency: DeployDependency({
                    deployedAddress: address(uint160(uint256(keccak256(abi.encode(entropy))))),
                    codeHash: keccak256(code)
                })
            });
        }
        return (deps, codes);
    }

    function testEncodedDependencyHashesIsParallelNetworksAndDependencies() external pure {
        assertEq(LibRainDeploy.encodedDependencyHashes(several()), parallelHashes(several()));
        assertEq(
            LibRainDeploy.encodedDependencyHashes(new NetworkDependency[](0)),
            abi.encode(new string[][](0), new DeployDependency[](0))
        );
    }

    function testEncodedDependencyHashesMatchesAbiEncode(uint256 count, uint256 seed) external pure {
        (NetworkDependency[] memory deps,) = seeded(count, seed);
        assertEq(LibRainDeploy.encodedDependencyHashes(deps), parallelHashes(deps));
    }

    function testEmptyDependencyHashesRoundTrip() external pure {
        assertEq(
            LibRainDeploy.decodedDependencyHashes(LibRainDeploy.encodedDependencyHashes(new NetworkDependency[](0)))
                .length,
            0
        );
    }

    function testSeveralDependencyHashesOnSeveralNetworksRoundTrip() external pure {
        NetworkDependency[] memory out =
            LibRainDeploy.decodedDependencyHashes(LibRainDeploy.encodedDependencyHashes(several()));
        assertEq(abi.encode(out), abi.encode(several()));
        assertEq(out.length, 3);
        assertEq(out[0].networks.length, 3);
        assertEq(out[0].networks[2], "base");
        assertEq(out[1].dependency.codeHash, keccak256(hex"0203"));
        assertEq(out[2].networks.length, 0);
        assertEq(out[2].dependency.deployedAddress, address(0xC0));
    }

    function testDependencyHashesRoundTrip(uint256 count, uint256 seed) external pure {
        (NetworkDependency[] memory deps,) = seeded(count, seed);
        assertEq(
            abi.encode(LibRainDeploy.decodedDependencyHashes(LibRainDeploy.encodedDependencyHashes(deps))),
            abi.encode(deps)
        );
    }

    /// A declared hash is carried as is, never hashed again, whatever word it is.
    function testDecodedDependencyHashesKeepsEachHashAsDeclared(address deployedAddress, bytes32 codeHash)
        external
        pure
    {
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(names("base"), DeployDependency(deployedAddress, codeHash));
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencyHashes(parallelHashes(deps));
        assertEq(out.length, 1);
        assertEq(out[0].dependency.deployedAddress, deployedAddress);
        assertEq(out[0].dependency.codeHash, codeHash);
        assertEq(out[0].networks.length, 1);
        assertEq(out[0].networks[0], "base");
    }

    /// The in-place decoder reads exactly what `abi.decode` reads, field for field.
    function testDecodedDependencyHashesMatchesAbiDecode(uint256 count, uint256 seed) external pure {
        (NetworkDependency[] memory deps,) = seeded(count, seed);
        bytes memory encoded = parallelHashes(deps);
        (string[][] memory networks, DeployDependency[] memory dependencies) =
            abi.decode(encoded, (string[][], DeployDependency[]));
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencyHashes(encoded);
        assertEq(out.length, dependencies.length);
        for (uint256 i = 0; i < out.length; i++) {
            assertEq(abi.encode(out[i].networks), abi.encode(networks[i]));
            assertEq(out[i].dependency.deployedAddress, dependencies[i].deployedAddress);
            assertEq(out[i].dependency.codeHash, dependencies[i].codeHash);
        }
    }

    function externalDecodedDependencyHashes(bytes memory encoded) external pure {
        LibRainDeploy.decodedDependencyHashes(encoded);
    }

    function testDecodedDependencyHashesRevertsWithMoreNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 2, 1));
        this.externalDecodedDependencyHashes(abi.encode(new string[][](2), new DeployDependency[](1)));
    }

    function testDecodedDependencyHashesRevertsWithFewerNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 1, 3));
        this.externalDecodedDependencyHashes(abi.encode(new string[][](1), new DeployDependency[](3)));
    }

    function testDecodedDependencyHashesRevertsOnAnyLengthMismatch(uint256 networksLength, uint256 dependenciesLength)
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
        this.externalDecodedDependencyHashes(
            abi.encode(new string[][](networksLength), new DeployDependency[](dependenciesLength))
        );
    }

    function expectHashesMalformed(bytes memory encoded) internal {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesMalformed.selector));
        this.externalDecodedDependencyHashes(encoded);
    }

    function testDecodedDependencyHashesRevertsShorterThanItsHead() external {
        expectHashesMalformed(hex"");
        expectHashesMalformed(new bytes(0x3f));
    }

    function testDecodedDependencyHashesRevertsOnAHeadOffsetPastTheEnd() external {
        bytes memory encoded = parallelHashes(several());
        expectHashesMalformed(setWord(bytes.concat(encoded), 0, encoded.length));
        expectHashesMalformed(setWord(bytes.concat(encoded), 0x20, type(uint256).max));
    }

    function testDecodedDependencyHashesRevertsOnACountPastTheEnd() external {
        bytes memory encoded = abi.encode(new string[][](0), new DeployDependency[](0));
        uint256 huge = type(uint256).max / 0x20;
        expectHashesMalformed(setWord(setWord(bytes.concat(encoded), 0x40, huge), 0x60, huge));
    }

    function testDecodedDependencyHashesRevertsOnADependencyCutShort() external {
        bytes memory encoded = parallelHashes(several());
        bytes memory cut = new bytes(encoded.length - 0x20);
        for (uint256 i = 0; i < cut.length; i++) {
            cut[i] = encoded[i];
        }
        expectHashesMalformed(cut);
    }

    function testDecodedDependencyHashesRevertsOnAnAddressWiderThan160Bits() external {
        bytes memory encoded = parallelHashes(only(address(0xA), hex"01"));
        uint256 at = locate(encoded, uint256(0xA));
        assertEq(slice(encoded, at + 0x20), keccak256(hex"01"));
        expectHashesMalformed(setWord(bytes.concat(encoded), at, uint256(1) << 160 | 0xA));
        expectHashesMalformed(setWord(bytes.concat(encoded), at, type(uint256).max));
    }

    function testDecodedDependencyHashesAcceptsTheWidestAddress() external pure {
        NetworkDependency[] memory out =
            LibRainDeploy.decodedDependencyHashes(parallelHashes(only(address(type(uint160).max), hex"01")));
        assertEq(out[0].dependency.deployedAddress, address(type(uint160).max));
    }

    function testDecodedDependencyHashesRevertsOnANetworkNameLongerThanTheEncoding() external {
        NetworkDependency[] memory deps = only(address(0xA), "");
        deps[0].networks = names("zz");
        bytes memory encoded = parallelHashes(deps);
        uint256 at = locate(encoded, 2);
        bytes32 name = "zz";
        assertEq(slice(encoded, at + 0x20), name);
        expectHashesMalformed(setWord(encoded, at, encoded.length));
    }

    function testDecodedDependencyHashesRevertsOnANetworksCountPastTheEnd() external {
        NetworkDependency[] memory deps = only(address(0xA), "");
        deps[0].networks = names("zz");
        bytes memory encoded = parallelHashes(deps);
        uint256 at = locate(encoded, 2);
        expectHashesMalformed(setWord(encoded, at - 0x40, type(uint256).max / 0x20));
    }

    function testDecodedDependenciesPairsTheParallelArraysByIndex() external pure {
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(parallel(several(), severalCodes()));
        assertEq(abi.encode(out), abi.encode(several()));
    }

    function testEmptyDependenciesDecode() external pure {
        assertEq(
            LibRainDeploy.decodedDependencies(abi.encode(new string[][](0), new EncodedDeployDependency[](0))).length,
            0
        );
    }

    function testDecodedDependenciesHashesEmptyCode() external pure {
        NetworkDependency[] memory out =
            LibRainDeploy.decodedDependencies(parallel(only(address(0xA0), ""), onlyCode("")));
        assertEq(out[0].dependency.codeHash, keccak256(""));
    }

    function testDependenciesDecodeEachCodeToItsHash(uint256 count, uint256 seed) external pure {
        (NetworkDependency[] memory deps, bytes[] memory codes) = seeded(count, seed);
        assertEq(abi.encode(LibRainDeploy.decodedDependencies(parallel(deps, codes))), abi.encode(deps));
    }

    function externalDecodedDependencies(bytes memory encoded) external pure {
        LibRainDeploy.decodedDependencies(encoded);
    }

    function testDecodedDependenciesRevertsWithMoreNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 2, 1));
        this.externalDecodedDependencies(abi.encode(new string[][](2), new EncodedDeployDependency[](1)));
    }

    function testDecodedDependenciesRevertsWithFewerNetworksThanDependencies() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DependenciesLengthMismatch.selector, 1, 3));
        this.externalDecodedDependencies(abi.encode(new string[][](1), new EncodedDeployDependency[](3)));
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
            abi.encode(new string[][](networksLength), new EncodedDeployDependency[](dependenciesLength))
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

    /// The in-place decoder reads exactly what `abi.decode` reads, field for field, hashing the code.
    function testDecodedDependenciesMatchesAbiDecode(uint256 count, uint256 seed) external pure {
        (NetworkDependency[] memory deps, bytes[] memory codes) = seeded(count, seed);
        bytes memory encoded = parallel(deps, codes);
        (string[][] memory networks, EncodedDeployDependency[] memory dependencies) =
            abi.decode(encoded, (string[][], EncodedDeployDependency[]));
        NetworkDependency[] memory out = LibRainDeploy.decodedDependencies(encoded);
        assertEq(out.length, dependencies.length);
        for (uint256 i = 0; i < out.length; i++) {
            assertEq(abi.encode(out[i].networks), abi.encode(networks[i]));
            assertEq(out[i].dependency.deployedAddress, dependencies[i].deployedAddress);
            assertEq(out[i].dependency.codeHash, keccak256(dependencies[i].runtimeCode));
        }
    }

    function testDecodedDependenciesRevertsShorterThanItsHead() external {
        expectMalformed(hex"");
        expectMalformed(new bytes(0x3f));
    }

    function testDecodedDependenciesRevertsOnAHeadOffsetPastTheEnd() external {
        bytes memory encoded = parallel(several(), severalCodes());
        expectMalformed(setWord(bytes.concat(encoded), 0, encoded.length));
        expectMalformed(setWord(bytes.concat(encoded), 0x20, type(uint256).max));
    }

    function testDecodedDependenciesRevertsOnACountPastTheEnd() external {
        bytes memory encoded = abi.encode(new string[][](0), new EncodedDeployDependency[](0));
        uint256 huge = type(uint256).max / 0x20;
        expectMalformed(setWord(setWord(bytes.concat(encoded), 0x40, huge), 0x60, huge));
    }

    function testDecodedDependenciesRevertsOnAnAddressWiderThan160Bits() external {
        bytes memory encoded = parallel(only(address(0xA), hex"01"), onlyCode(hex"01"));
        uint256 at = locate(encoded, uint256(0xA));
        expectMalformed(setWord(encoded, at, uint256(1) << 160 | 0xA));
    }

    function testDecodedDependenciesRevertsOnRuntimeCodeLongerThanTheEncoding() external {
        bytes memory encoded = parallel(only(address(0xA), hex"0102"), onlyCode(hex"0102"));
        uint256 at = locate(encoded, 2);
        bytes32 code = hex"0102";
        assertEq(slice(encoded, at + 0x20), code);
        expectMalformed(setWord(encoded, at, encoded.length));
    }

    function testDecodedDependenciesRevertsOnANetworkNameLongerThanTheEncoding() external {
        NetworkDependency[] memory deps = only(address(0xA), "");
        deps[0].networks = names("zz");
        bytes memory encoded = parallel(deps, onlyCode(""));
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
