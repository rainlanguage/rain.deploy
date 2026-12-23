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

/// Each test uses catalogue entries no other test does, so no two tests share a manifest file.
contract DeclaredSubgraphManifestsScriptWriteSubgraphManifestsTest is Test {
    string internal constant STALE = "stale";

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

    function ownSource(uint256 index) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: vm.addr(index + 1), startBlock: index * 1000 + 1, subgraph: ""});
        return dataSources;
    }

    function leave(GivenStatesDeclaredSubgraphManifestsScript script, uint256 index) internal {
        vm.createDir(string.concat(script.SUBGRAPH_DIR(), "/manifests"), true);
        vm.writeFile(path(script, index), STALE);
    }

    function assertOwnManifest(GivenStatesDeclaredSubgraphManifestsScript script, uint256 index) internal view {
        assertEq(
            vm.readFile(path(script, index)),
            LibSubgraphManifest.render(
                vm, script.SUBGRAPH_DIR(), script.FRAMEWORK_DIR(), network(index).graphNetwork, ownSource(index)
            )
        );
    }

    function testWriteSubgraphManifestsWritesEachDeclaredChainWithDataSourcesItsNetworksManifest() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        leave(script, 0);
        script.declare(network(0).chainId, ownSource(0));
        script.declare(network(1).chainId, ownSource(1));
        script.writeSubgraphManifests();
        assertOwnManifest(script, 0);
        assertOwnManifest(script, 1);
    }

    function testWriteSubgraphManifestsKeepsNoManifestForAChainDeclaringNoDataSourceAndLeavesAnUndeclaredChainsFile()
        external
    {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        leave(script, 2);
        if (vm.exists(path(script, 3))) vm.removeFile(path(script, 3));
        leave(script, 4);
        script.declare(network(2).chainId, new DataSource[](0));
        script.declare(network(3).chainId, new DataSource[](0));
        script.writeSubgraphManifests();
        assertFalse(vm.exists(path(script, 2)));
        assertFalse(vm.exists(path(script, 3)));
        assertEq(vm.readFile(path(script, 4)), STALE);
    }

    function testWriteSubgraphManifestsRefusesADeclaredChainOutsideTheCatalogue() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        script.declare(9911, ownSource(5));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.ChainIdNotInCatalogue.selector, 9911));
        script.writeSubgraphManifests();
    }

    function testRunWritesTheManifests() external {
        GivenStatesDeclaredSubgraphManifestsScript script = new GivenStatesDeclaredSubgraphManifestsScript();
        if (vm.exists(path(script, 6))) vm.removeFile(path(script, 6));
        script.declare(network(6).chainId, ownSource(6));
        script.run();
        assertOwnManifest(script, 6);
    }
}
