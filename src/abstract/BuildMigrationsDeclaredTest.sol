// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {MIGRATION_HEAD_GENESIS} from "../interface/IMigrationRegistryV5.sol";
import {LibMigrationRegistryDeploy} from "../generated/LibMigrationRegistryDeploy.sol";
import {SupportedNetwork} from "../lib/LibRainDeploy.sol";

/// @title BuildMigrationsDeclaredTest
/// @notice Every migration the scripts declare, read from the manifest
/// `BuildMigrationsScript` writes.
abstract contract BuildMigrationsDeclaredTest is Test {
    function manifestPath() internal view virtual returns (string memory) {
        return "migrations.json";
    }

    function writer() internal pure virtual returns (address);

    function namespace() internal pure virtual returns (bytes32);

    function lineNetworks() internal pure virtual returns (SupportedNetwork[] memory);

    function index(string memory at, uint256 i) internal pure returns (string memory) {
        return string.concat(at, "[", vm.toString(i), "]");
    }

    function row(uint256 i) internal pure returns (string memory) {
        return index(".migrations", i);
    }

    function chain(uint256 i, uint256 chainId) internal pure returns (string memory) {
        return string.concat(row(i), ".chains.", vm.toString(chainId));
    }

    function idOf(string memory json, uint256 i) internal pure returns (bytes32) {
        return vm.parseJsonBytes32(json, string.concat(row(i), ".id"));
    }

    function ontoOf(string memory json, uint256 i, uint256 chainId) internal pure returns (bytes32) {
        return vm.parseJsonBytes32(json, string.concat(chain(i, chainId), ".onto"));
    }

    function manifest() internal view returns (string memory, uint256) {
        string memory json = vm.readFile(manifestPath());
        uint256 rows = 0;
        while (vm.keyExistsJson(json, row(rows))) rows++;
        assertGt(rows, 0);
        return (json, rows);
    }

    /// @dev Each chain's rows in line order, walked from genesis; fails unless
    /// every row is on the one line.
    function line(string memory json, uint256 rows, uint256 chainId) internal pure returns (uint256[] memory) {
        uint256[] memory order = new uint256[](rows);
        bool[] memory seen = new bool[](rows);
        bytes32 lineHead = MIGRATION_HEAD_GENESIS;
        for (uint256 step = 0; step < rows; step++) {
            uint256 found = type(uint256).max;
            for (uint256 i = 0; i < rows; i++) {
                if (ontoOf(json, i, chainId) != lineHead) continue;
                assertEq(found, type(uint256).max, chain(i, chainId));
                found = i;
            }
            assertNotEq(found, type(uint256).max, string.concat(vm.toString(chainId), ": line ends early"));
            assertFalse(seen[found], chain(found, chainId));
            seen[found] = true;
            order[step] = found;
            lineHead = idOf(json, found);
        }
        return order;
    }

    function testTheManifestIsTheLine() external view {
        (string memory json,) = manifest();
        assertEq(vm.parseJsonUint(json, ".version"), 2);
        assertEq(vm.parseJsonBytes32(json, ".genesis"), MIGRATION_HEAD_GENESIS);
        assertEq(vm.parseJsonAddress(json, ".writer"), writer());
        assertEq(vm.parseJsonBytes32(json, ".namespace"), namespace());
    }

    function testEveryRowIsAScriptKeyedByItsPath() external view {
        (string memory json, uint256 rows) = manifest();
        for (uint256 i = 0; i < rows; i++) {
            string memory script = vm.parseJsonString(json, string.concat(row(i), ".script"));
            assertTrue(vm.exists(script), script);
            assertEq(idOf(json, i), keccak256(bytes(script)), script);
        }
    }

    function testTheNetworksAreEveryChainWithALine() external view {
        (string memory json,) = manifest();
        SupportedNetwork[] memory nets = lineNetworks();
        assertEq(vm.parseJsonKeys(json, ".networks").length, nets.length);
        for (uint256 n = 0; n < nets.length; n++) {
            string memory at = string.concat(".networks.", vm.toString(nets[n].chainId));
            assertEq(vm.parseJsonString(json, string.concat(at, ".network")), nets[n].name, at);
            assertEq(
                vm.parseJsonAddress(json, string.concat(at, ".registry")),
                LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS,
                at
            );
        }
    }

    function testEveryRowIsDeclaredOnEveryChainWithALine() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = lineNetworks();
        for (uint256 i = 0; i < rows; i++) {
            assertEq(vm.parseJsonKeys(json, string.concat(row(i), ".chains")).length, nets.length, row(i));
            for (uint256 n = 0; n < nets.length; n++) {
                assertTrue(vm.keyExistsJson(json, chain(i, nets[n].chainId)), chain(i, nets[n].chainId));
            }
        }
    }

    function testEachChainIsOneLineFromGenesis() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = lineNetworks();
        for (uint256 n = 0; n < nets.length; n++) {
            line(json, rows, nets[n].chainId);
        }
    }
}
