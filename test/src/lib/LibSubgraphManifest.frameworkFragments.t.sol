// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DataSource} from "../../../src/lib/LibDeclaredState.sol";
import {LibSubgraphManifest} from "../../../src/lib/LibSubgraphManifest.sol";

/// Reads rain.deploy's own fragments under `subgraph/declared` and its own `subgraph/subgraph.yaml`.
contract LibSubgraphManifestFrameworkFragmentsTest is Test {
    string internal constant FRAMEWORK_DIR = "subgraph";
    string internal constant SUBGRAPH_DIR = "deploy/subgraph";
    string internal constant GRAPH_NETWORK = "arbitrum-one";

    function declaredSources() internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](3);
        dataSources[0] =
            DataSource({target: 0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9, startBlock: 21000000, subgraph: ""});
        dataSources[1] = DataSource({target: 0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A, startBlock: 7, subgraph: ""});
        dataSources[2] = DataSource({target: 0xd708186f68D527B64c001398550627508205EE31, startBlock: 0, subgraph: ""});
        return dataSources;
    }

    function rendered(DataSource[] memory dataSources) internal view returns (string memory) {
        return LibSubgraphManifest.render(vm, SUBGRAPH_DIR, FRAMEWORK_DIR, GRAPH_NETWORK, dataSources);
    }

    function count(string memory text, string memory needle) internal pure returns (uint256) {
        return vm.split(text, needle).length - 1;
    }

    function following(string memory text, string memory marker) internal pure returns (string memory) {
        bytes memory source = bytes(text);
        uint256 at = vm.indexOf(text, marker);
        assertLt(at, source.length, marker);
        uint256 start = at + bytes(marker).length;
        bytes memory rest = new bytes(source.length - start);
        for (uint256 i = 0; i < rest.length; i++) {
            rest[i] = source[start + i];
        }
        return string(rest);
    }

    function startsWith(string memory text, string memory prefix) internal pure returns (bool) {
        return vm.indexOf(text, prefix) == 0;
    }

    /// Every `event` of `yaml` joined to the `handler` on the line after it.
    function eventHandlers(string memory yaml) internal pure returns (string[] memory) {
        string[] memory lines = vm.split(yaml, "\n");
        string[] memory found = new string[](lines.length);
        uint256 length = 0;
        for (uint256 i = 0; i < lines.length; i++) {
            string memory line = vm.trim(lines[i]);
            if (!startsWith(line, "- event: ")) continue;
            assertLt(i + 1, lines.length, line);
            string memory handler = vm.trim(lines[i + 1]);
            assertTrue(startsWith(handler, "handler: "), line);
            found[length] = string.concat(line, " ", handler);
            length++;
        }
        string[] memory handlers = new string[](length);
        for (uint256 i = 0; i < length; i++) {
            handlers[i] = found[i];
        }
        return handlers;
    }

    function occurrences(string[] memory items, string memory item) internal pure returns (uint256) {
        uint256 total = 0;
        for (uint256 i = 0; i < items.length; i++) {
            if (keccak256(bytes(items[i])) == keccak256(bytes(item))) total++;
        }
        return total;
    }

    function testRenderOfTheFrameworkFragmentsLeavesNoPlaceholder() external view {
        string memory manifest = rendered(declaredSources());
        assertFalse(vm.contains(manifest, LibSubgraphManifest.FRAMEWORK_DIR));
        assertFalse(vm.contains(manifest, LibSubgraphManifest.NAME));
        assertFalse(vm.contains(manifest, LibSubgraphManifest.NETWORK));
        assertFalse(vm.contains(manifest, LibSubgraphManifest.ADDRESS));
        assertFalse(vm.contains(manifest, LibSubgraphManifest.START_BLOCK));
    }

    function testRenderOfTheFrameworkFragmentsHoldsOneDataSourcePerDeclaredEntryWithItsAddressStartAndNetwork()
        external
        view
    {
        DataSource[] memory declared = declaredSources();
        string memory manifest = rendered(declared);
        assertEq(count(manifest, "address: "), declared.length);
        assertEq(count(manifest, "startBlock: "), declared.length);
        assertEq(count(manifest, "network: "), declared.length);
        assertEq(count(manifest, string.concat("network: ", GRAPH_NETWORK, "\n")), declared.length);
        uint256 previous = 0;
        for (uint256 i = 0; i < declared.length; i++) {
            string memory target = vm.toString(declared[i].target);
            string memory addressLine = string.concat("address: \"", target, "\"\n");
            string memory startLine = string.concat("startBlock: ", vm.toString(declared[i].startBlock), "\n");
            assertEq(count(manifest, string.concat("name: Declared", target, "\n")), 1, target);
            assertEq(count(manifest, addressLine), 1, target);
            assertEq(count(manifest, startLine), 1, target);
            uint256 addressAt = vm.indexOf(manifest, addressLine);
            uint256 startAt = vm.indexOf(manifest, startLine);
            assertGt(addressAt, previous, target);
            assertGt(startAt, addressAt, target);
            previous = startAt;
        }
    }

    function testRenderOfTheFrameworkFragmentsHoldsNoDataSourceWhenNoneIsDeclared() external view {
        string memory manifest = rendered(new DataSource[](0));
        assertFalse(vm.contains(manifest, LibSubgraphManifest.FRAMEWORK_DIR));
        assertEq(count(manifest, "address: "), 0);
        assertEq(count(manifest, "startBlock: "), 0);
        assertEq(count(manifest, "network: "), 0);
    }

    function testTheDeclaredDataSourceHandlesExactlyTheEventsOfTheWatchedTemplate() external view {
        string[] memory declared =
            eventHandlers(vm.readFile(string.concat(FRAMEWORK_DIR, LibSubgraphManifest.DATA_SOURCE)));
        string memory templates = following(vm.readFile("subgraph/subgraph.yaml"), "\ntemplates:\n");
        string[] memory watched = eventHandlers(vm.split(following(templates, "name: Watched\n"), "\n  - ")[0]);
        assertGt(declared.length, 0);
        assertEq(declared.length, watched.length);
        for (uint256 i = 0; i < declared.length; i++) {
            assertEq(occurrences(watched, declared[i]), 1, declared[i]);
            assertEq(occurrences(declared, watched[i]), 1, watched[i]);
        }
    }
}
