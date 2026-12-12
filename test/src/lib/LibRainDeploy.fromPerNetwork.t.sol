// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    LibRainDeploy,
    DeployDependency,
    NetworkDependency,
    PerNetworkDependency
} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployFromPerNetworkTest is Test {
    function entry(string memory network, address at, bytes memory code)
        internal
        pure
        returns (PerNetworkDependency memory)
    {
        return PerNetworkDependency({
            network: network, dependency: DeployDependency({deployedAddress: at, runtimeCode: code})
        });
    }

    function names(string memory a) internal pure returns (string[] memory) {
        string[] memory out = new string[](1);
        out[0] = a;
        return out;
    }

    function names(string memory a, string memory b) internal pure returns (string[] memory) {
        string[] memory out = new string[](2);
        out[0] = a;
        out[1] = b;
        return out;
    }

    function names(string memory a, string memory b, string memory c) internal pure returns (string[] memory) {
        string[] memory out = new string[](3);
        out[0] = a;
        out[1] = b;
        out[2] = c;
        return out;
    }

    function assertEntry(NetworkDependency memory got, string[] memory networks, address at, bytes memory code)
        internal
        pure
    {
        assertEq(got.networks, networks);
        assertEq(got.dependency.deployedAddress, at);
        assertEq(got.dependency.runtimeCode, code);
    }

    /// An empty record has no dependencies.
    function testEmptyRecordHasNoDependencies() external pure {
        assertEq(LibRainDeploy.fromPerNetwork(abi.encode(new PerNetworkDependency[](0))).length, 0);
    }

    /// The same address and code on several networks is one entry listing those networks in record order.
    function testSameAddressAndCodeMergeAcrossNetworks() external pure {
        PerNetworkDependency[] memory flat = new PerNetworkDependency[](3);
        flat[0] = entry("arbitrum", address(0x1234), hex"00");
        flat[1] = entry("base", address(0x1234), hex"00");
        flat[2] = entry("polygon", address(0x1234), hex"00");
        NetworkDependency[] memory out = LibRainDeploy.fromPerNetwork(abi.encode(flat));
        assertEq(out.length, 1);
        assertEntry(out[0], names("arbitrum", "base", "polygon"), address(0x1234), hex"00");
    }

    /// The same address with different code on different networks stays separate, each with its own networks.
    function testSameAddressDifferentCodeStaysSeparate() external pure {
        PerNetworkDependency[] memory flat = new PerNetworkDependency[](4);
        flat[0] = entry("arbitrum", address(0x1234), hex"00");
        flat[1] = entry("base", address(0x1234), hex"01");
        flat[2] = entry("polygon", address(0x1234), hex"00");
        flat[3] = entry("flare", address(0x1234), hex"01");
        NetworkDependency[] memory out = LibRainDeploy.fromPerNetwork(abi.encode(flat));
        assertEq(out.length, 2);
        assertEntry(out[0], names("arbitrum", "polygon"), address(0x1234), hex"00");
        assertEntry(out[1], names("base", "flare"), address(0x1234), hex"01");
    }

    /// The same code at different addresses stays separate.
    function testSameCodeDifferentAddressStaysSeparate() external pure {
        PerNetworkDependency[] memory flat = new PerNetworkDependency[](3);
        flat[0] = entry("arbitrum", address(0x1234), hex"00");
        flat[1] = entry("arbitrum", address(0x5678), hex"00");
        flat[2] = entry("base", address(0x5678), hex"00");
        NetworkDependency[] memory out = LibRainDeploy.fromPerNetwork(abi.encode(flat));
        assertEq(out.length, 2);
        assertEntry(out[0], names("arbitrum"), address(0x1234), hex"00");
        assertEntry(out[1], names("arbitrum", "base"), address(0x5678), hex"00");
    }

    /// A 0.1.57 record, network-major as `onNetworks` used to emit it, merges back to one entry per dependency in
    /// first-recorded order.
    function testNetworkMajorRecordMergesToOneEntryPerDependency() external pure {
        PerNetworkDependency[] memory flat = new PerNetworkDependency[](6);
        flat[0] = entry("arbitrum", address(0xA), hex"0a");
        flat[1] = entry("arbitrum", address(0xB), hex"0b");
        flat[2] = entry("base", address(0xA), hex"0a");
        flat[3] = entry("base", address(0xB), hex"0b");
        flat[4] = entry("polygon", address(0xA), hex"0a");
        flat[5] = entry("polygon", address(0xB), hex"0b");
        NetworkDependency[] memory out = LibRainDeploy.fromPerNetwork(abi.encode(flat));
        assertEq(out.length, 2);
        assertEntry(out[0], names("arbitrum", "base", "polygon"), address(0xA), hex"0a");
        assertEntry(out[1], names("arbitrum", "base", "polygon"), address(0xB), hex"0b");
    }

    /// Every recorded (network, address, code) is required by exactly the merged entries' networks: nothing is
    /// lost, nothing is added, and no two entries share an address and code.
    function testMergeKeepsEveryRecordedRequirement(
        uint8[] memory networkIds,
        uint8[] memory addressIds,
        uint8[] memory codeIds
    ) external pure {
        uint256 n = networkIds.length;
        if (addressIds.length < n) n = addressIds.length;
        if (codeIds.length < n) n = codeIds.length;
        if (n > 24) n = 24;
        string[4] memory networkNames = ["arbitrum", "base", "polygon", "flare"];
        PerNetworkDependency[] memory flat = new PerNetworkDependency[](n);
        for (uint256 i = 0; i < n; i++) {
            flat[i] = entry(
                networkNames[networkIds[i] % 4],
                address(uint160(1 + addressIds[i] % 3)),
                abi.encodePacked(uint8(codeIds[i] % 2))
            );
        }
        NetworkDependency[] memory out = LibRainDeploy.fromPerNetwork(abi.encode(flat));

        uint256 total = 0;
        for (uint256 j = 0; j < out.length; j++) {
            total += out[j].networks.length;
            for (uint256 k = j + 1; k < out.length; k++) {
                assertFalse(
                    out[j].dependency.deployedAddress == out[k].dependency.deployedAddress
                        && keccak256(out[j].dependency.runtimeCode) == keccak256(out[k].dependency.runtimeCode),
                    "unmerged"
                );
            }
        }
        assertEq(total, n, "network count");

        for (uint256 i = 0; i < n; i++) {
            bool found = false;
            for (uint256 j = 0; j < out.length; j++) {
                if (
                    out[j].dependency.deployedAddress == flat[i].dependency.deployedAddress
                        && keccak256(out[j].dependency.runtimeCode) == keccak256(flat[i].dependency.runtimeCode)
                        && LibRainDeploy.requiredOn(out[j], flat[i].network)
                ) {
                    found = true;
                }
            }
            assertTrue(found, "lost");
        }
    }
}
