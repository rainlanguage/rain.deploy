// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DataSource} from "../../../src/lib/LibDeclaredState.sol";
import {LibRainDeploy, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {LibSubgraphManifest} from "../../../src/lib/LibSubgraphManifest.sol";
import {
    GivenStatesDeclaredSubgraphManifestsScript
} from "../../concrete/GivenStatesDeclaredSubgraphManifestsScript.sol";

/// Uses the catalogue entries 5, 7, 8 and 9, which the other test contract of this script leaves alone, one per test.
contract DeclaredSubgraphManifestsScriptNamedDataSourcesTest is Test {
    string internal constant STALE = "stale";
    string internal constant NAME = "ledger";

    function network(uint256 index) internal pure returns (SupportedNetwork memory) {
        return LibRainDeploy.supportedNetworkConfigs()[index];
    }

    function path(GivenStatesDeclaredSubgraphManifestsScript script, uint256 index)
        internal
        view
        returns (string memory)
    {
        return string.concat(script.SUBGRAPH_DIR(), "/manifests/", network(index).graphNetwork, ".yaml");
    }

    function leave(GivenStatesDeclaredSubgraphManifestsScript script, uint256 index) internal {
        vm.createDir(string.concat(script.SUBGRAPH_DIR(), "/manifests"), true);
        vm.writeFile(path(script, index), STALE);
    }

    function rendered(GivenStatesDeclaredSubgraphManifestsScript script, uint256 index, DataSource[] memory dataSources)
        internal
        view
        returns (string memory)
    {
        return LibSubgraphManifest.render(
            vm, script.SUBGRAPH_DIR(), script.FRAMEWORK_DIR(), network(index).graphNetwork, dataSources
        );
    }

    function testWriteSubgraphManifestsRendersOnlyTheUnnamedDataSourcesOfAChain() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        DataSource[] memory declared = new DataSource[](4);
        declared[0] = DataSource({target: vm.addr(71), startBlock: 7001, subgraph: ""});
        declared[1] = DataSource({target: vm.addr(72), startBlock: 7002, subgraph: NAME});
        declared[2] = DataSource({target: vm.addr(73), startBlock: 7003, subgraph: "registry"});
        declared[3] = DataSource({target: vm.addr(74), startBlock: 7004, subgraph: ""});
        DataSource[] memory unnamed = new DataSource[](2);
        unnamed[0] = declared[0];
        unnamed[1] = declared[3];
        leave(script, 7);
        script.declare(network(7).chainId, declared);
        script.writeSubgraphManifests();
        assertEq(vm.readFile(path(script, 7)), rendered(script, 7, unnamed));
        assertNotEq(rendered(script, 7, unnamed), rendered(script, 7, declared));
    }

    function testWriteSubgraphManifestsRendersAContractDeclaredUnnamedAndUnderANameFromItsUnnamedDataSource()
        external
    {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        DataSource[] memory declared = new DataSource[](2);
        declared[0] = DataSource({target: vm.addr(51), startBlock: 5009, subgraph: NAME});
        declared[1] = DataSource({target: vm.addr(51), startBlock: 5001, subgraph: ""});
        DataSource[] memory unnamed = new DataSource[](1);
        unnamed[0] = declared[1];
        if (vm.exists(path(script, 5))) vm.removeFile(path(script, 5));
        script.declare(network(5).chainId, declared);
        script.writeSubgraphManifests();
        assertEq(vm.readFile(path(script, 5)), rendered(script, 5, unnamed));
        assertNotEq(rendered(script, 5, unnamed), rendered(script, 5, declared));
    }

    function testWriteSubgraphManifestsRemovesTheManifestOfAChainWhoseDataSourcesAreAllNamed() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        DataSource[] memory declared = new DataSource[](2);
        declared[0] = DataSource({target: vm.addr(81), startBlock: 8001, subgraph: NAME});
        declared[1] = DataSource({target: vm.addr(82), startBlock: 8002, subgraph: "registry"});
        leave(script, 8);
        script.declare(network(8).chainId, declared);
        script.writeSubgraphManifests();
        assertFalse(vm.exists(path(script, 8)));
    }

    function testWriteSubgraphManifestsWritesNoManifestForAChainWhoseDataSourcesAreAllNamed() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        DataSource[] memory declared = new DataSource[](1);
        declared[0] = DataSource({target: vm.addr(91), startBlock: 9001, subgraph: NAME});
        if (vm.exists(path(script, 9))) vm.removeFile(path(script, 9));
        script.declare(network(9).chainId, declared);
        script.writeSubgraphManifests();
        assertFalse(vm.exists(path(script, 9)));
    }
}
