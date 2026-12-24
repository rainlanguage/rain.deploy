// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateSubgraphDataSourcesJsonTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant FIRST = 0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9;
    uint256 internal constant FIRST_START = 21000000;
    address internal constant SECOND = 0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A;
    uint256 internal constant SECOND_START = 7;
    string internal constant EMITTED = "test/fixture-subgraph/subgraph-sources.txt";

    function state(DataSource[] memory dataSources) internal view returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: new Resource[](0), dataSources: dataSources
        });
    }

    function entry(address target, uint256 startBlock, string memory subgraph) internal pure returns (string memory) {
        return string.concat(
            "{\"target\":\"",
            vm.toString(target),
            "\",\"startBlock\":",
            vm.toString(startBlock),
            ",\"subgraph\":\"",
            subgraph,
            "\"}"
        );
    }

    function assertEntry(string memory json, uint256 index, DataSource memory dataSource) internal pure {
        string memory path = string.concat("[", vm.toString(index), "]");
        assertEq(vm.parseJsonKeys(json, path).length, 3);
        assertEq(vm.parseJsonAddress(json, string.concat(path, ".target")), dataSource.target);
        assertEq(vm.parseJsonUint(json, string.concat(path, ".startBlock")), dataSource.startBlock);
        assertEq(vm.parseJsonString(json, string.concat(path, ".subgraph")), dataSource.subgraph);
    }

    function testSubgraphDataSourcesJsonNoDataSourcesIsAnEmptyList() external view {
        assertEq(LibDeclaredState.subgraphDataSourcesJson(state(new DataSource[](0))), "[]");
    }

    /// `tools/subgraph-snapshot/tests/data_sources.rs` parses the same file.
    function testSubgraphDataSourcesJsonOfSeveralIsTheFileTheSnapshotToolParses() external view {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: FIRST, startBlock: FIRST_START, subgraph: ""});
        dataSources[1] = DataSource({target: SECOND, startBlock: SECOND_START, subgraph: ""});
        assertEq(LibDeclaredState.subgraphDataSourcesJson(state(dataSources)), vm.readFile(EMITTED));
    }

    function testSubgraphDataSourcesJsonEntryIsChecksummedTargetAndDecimalBlock(address target, uint256 startBlock)
        external
        view
    {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: target, startBlock: startBlock, subgraph: ""});
        assertEq(
            LibDeclaredState.subgraphDataSourcesJson(state(dataSources)),
            string.concat("[", entry(target, startBlock, ""), "]")
        );
    }

    function testSubgraphDataSourcesJsonListsEveryDataSourceInDeclaredOrder(
        address[3] memory targets,
        uint256[3] memory startBlocks
    ) external view {
        DataSource[] memory dataSources = new DataSource[](3);
        string memory expected = "[";
        for (uint256 i = 0; i < 3; i++) {
            dataSources[i] = DataSource({target: targets[i], startBlock: startBlocks[i], subgraph: ""});
            expected = string.concat(expected, i == 0 ? "" : ",", entry(targets[i], startBlocks[i], ""));
        }
        assertEq(LibDeclaredState.subgraphDataSourcesJson(state(dataSources)), string.concat(expected, "]"));
    }

    function testSubgraphDataSourcesJsonParsesBackToTheDeclaredValues(
        address[3] memory targets,
        uint256[3] memory startBlocks
    ) external view {
        DataSource[] memory dataSources = new DataSource[](3);
        for (uint256 i = 0; i < 3; i++) {
            dataSources[i] = DataSource({target: targets[i], startBlock: startBlocks[i], subgraph: ""});
        }
        string memory json = LibDeclaredState.subgraphDataSourcesJson(state(dataSources));
        for (uint256 i = 0; i < 3; i++) {
            assertEntry(json, i, dataSources[i]);
        }
        assertFalse(vm.keyExistsJson(json, "[3]"));
    }
}
