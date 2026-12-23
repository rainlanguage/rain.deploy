// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DataSource} from "../../../src/lib/LibDeclaredState.sol";
import {LibSubgraphManifest} from "../../../src/lib/LibSubgraphManifest.sol";

/// Renders the fragments under `test/fixture-subgraph/framework`, which carry each placeholder the lib replaces.
contract LibSubgraphManifestRenderTest is Test {
    string internal constant FRAMEWORK_DIR = "test/fixture-subgraph/framework";
    string internal constant SUBGRAPH_DIR = "deploy/subgraph";
    string internal constant FRAMEWORK = "../../../test/fixture-subgraph/framework";
    address internal constant FIRST = 0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9;
    address internal constant SECOND = 0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A;

    function header() internal pure returns (string memory) {
        return string.concat("schema:\n  file: ", FRAMEWORK, "/schema.graphql\ndataSources:\n");
    }

    function entry(string memory target, string memory start) internal pure returns (string memory) {
        return string.concat(
            string.concat("- name: Declared", target, "\n  network: matic\n  source:\n    address: \"", target),
            string.concat("\"\n    startBlock: ", start, "\n  abi: ", FRAMEWORK, "/abis/Watched.json\n"),
            string.concat("  file: ", FRAMEWORK, "/src/watched.ts\n")
        );
    }

    function testFrameworkFromManifestClimbsOnceForManifestsAndOncePerSubgraphDirSegment() external pure {
        assertEq(LibSubgraphManifest.frameworkFromManifest(vm, "subgraph", "lib/x/subgraph"), "../../lib/x/subgraph");
        assertEq(LibSubgraphManifest.frameworkFromManifest(vm, "a/b/c", "f"), "../../../../f");
    }

    function testFixtureFragmentsCarryEveryPlaceholder() external view {
        string memory fragments = string.concat(
            vm.readFile(string.concat(FRAMEWORK_DIR, LibSubgraphManifest.HEADER)),
            vm.readFile(string.concat(FRAMEWORK_DIR, LibSubgraphManifest.DATA_SOURCE))
        );
        assertTrue(vm.contains(fragments, LibSubgraphManifest.FRAMEWORK_DIR));
        assertTrue(vm.contains(fragments, LibSubgraphManifest.NAME));
        assertTrue(vm.contains(fragments, LibSubgraphManifest.NETWORK));
        assertTrue(vm.contains(fragments, LibSubgraphManifest.ADDRESS));
        assertTrue(vm.contains(fragments, LibSubgraphManifest.START_BLOCK));
    }

    function testRenderWritesTheHeaderOnceThenEachDataSourceInOrderWithEveryPlaceholderReplaced() external view {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: FIRST, startBlock: 21000000, subgraph: ""});
        dataSources[1] = DataSource({target: SECOND, startBlock: 7, subgraph: ""});
        assertEq(
            LibSubgraphManifest.render(vm, SUBGRAPH_DIR, FRAMEWORK_DIR, "matic", dataSources),
            string.concat(
                header(),
                entry("0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9", "21000000"),
                entry("0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A", "7")
            )
        );
    }

    function testRenderOfNoDataSourcesIsTheHeaderAlone() external view {
        assertEq(LibSubgraphManifest.render(vm, SUBGRAPH_DIR, FRAMEWORK_DIR, "matic", new DataSource[](0)), header());
    }
}
