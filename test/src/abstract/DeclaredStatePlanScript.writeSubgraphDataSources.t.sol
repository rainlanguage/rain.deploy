// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../../src/abstract/DeclaredStates.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {DataSource} from "../../../src/lib/LibDeclaredState.sol";
import {GivenStatesDeclaredStatePlanScript} from "../../concrete/GivenStatesDeclaredStatePlanScript.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

/// Each test declares its own chain ids, so no two tests share a file.
contract DeclaredStatePlanScriptWriteSubgraphDataSourcesTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    MockPlannedCallsResourceKind internal safeKind;

    function setUp() public {
        LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        safeKind = new MockPlannedCallsResourceKind();
    }

    function path(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view returns (string memory) {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), ".subgraph-sources.json");
    }

    function sourceTarget(uint256 chainId) internal pure returns (address) {
        return vm.addr(chainId);
    }

    function sourceStart(uint256 chainId) internal pure returns (uint256) {
        return chainId * 1000 + 1;
    }

    /// One data source no other chain declares.
    function ownSource(uint256 chainId) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: sourceTarget(chainId), startBlock: sourceStart(chainId), subgraph: ""});
        return dataSources;
    }

    function planScript() internal returns (GivenStatesDeclaredStatePlanScript) {
        GivenStatesDeclaredStatePlanScript script = new GivenStatesDeclaredStatePlanScript();
        vm.createDir(script.EXPECTED_STATE_DIR(), true);
        return script;
    }

    function declare(GivenStatesDeclaredStatePlanScript script, uint256 chainId, DataSource[] memory dataSources)
        internal
    {
        if (vm.exists(path(script, chainId))) vm.removeFile(path(script, chainId));
        Resource[] memory resources = new Resource[](1);
        resources[0] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        script.declareWithDataSources(chainId, ROOT_SAFE, resources, dataSources);
    }

    function assertOwnSourceWritten(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view {
        assertEq(
            vm.readFile(path(script, chainId)),
            string.concat(
                "[{\"target\":\"",
                vm.toString(sourceTarget(chainId)),
                "\",\"startBlock\":",
                vm.toString(sourceStart(chainId)),
                ",\"subgraph\":\"\"}]"
            )
        );
    }

    function testWriteSubgraphDataSourcesWritesEachDeclaredChainItsOwnSourcesFromAnUndeclaredChain() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9511, ownSource(9511));
        declare(script, 9512, ownSource(9512));
        declare(script, 9513, ownSource(9513));
        vm.chainId(9598);
        script.writeSubgraphDataSources();
        assertOwnSourceWritten(script, 9511);
        assertOwnSourceWritten(script, 9512);
        assertOwnSourceWritten(script, 9513);
    }

    function testWriteSubgraphDataSourcesWritesAnEmptyListForAChainDeclaringNone() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9611, ownSource(9611));
        declare(script, 9612, new DataSource[](0));
        declare(script, 9613, ownSource(9613));
        script.writeSubgraphDataSources();
        assertOwnSourceWritten(script, 9611);
        assertEq(vm.readFile(path(script, 9612)), "[]");
        assertOwnSourceWritten(script, 9613);
    }

    function testWriteSubgraphDataSourcesRefusesADuplicateChainBeforeWriting() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9711, ownSource(9711));
        declare(script, 9712, ownSource(9712));
        declare(script, 9711, ownSource(9711));
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.DuplicateDeclaredStateForChain.selector, 9711));
        script.writeSubgraphDataSources();
        assertFalse(vm.exists(path(script, 9711)));
        assertFalse(vm.exists(path(script, 9712)));
    }

    function testRunWritesEveryDeclaredChainsSubgraphDataSources() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9811, ownSource(9811));
        declare(script, 9812, ownSource(9812));
        declare(script, 9813, ownSource(9813));
        vm.chainId(9812);
        script.run();
        assertOwnSourceWritten(script, 9811);
        assertOwnSourceWritten(script, 9812);
        assertOwnSourceWritten(script, 9813);
    }
}
