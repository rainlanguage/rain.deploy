// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibMigrationRegistry} from "../../../src/lib/LibMigrationRegistry.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MultiChainDeclaredStatePlanScript} from "../../concrete/MultiChainDeclaredStatePlanScript.sol";

contract DeclaredStatePlanScriptRegistryWithoutCodeTest is Test {
    address internal constant REGISTRY = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;

    function path(MultiChainDeclaredStatePlanScript script, uint256 chainId, string memory suffix)
        internal
        view
        returns (string memory)
    {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), suffix);
    }

    function testRunRefusesWhereTheRegistryHasNoCodeAndTheFilesWrittenBeforeThePlanStay() external {
        uint256[] memory chainIds = new uint256[](2);
        chainIds[0] = 11801;
        chainIds[1] = 11802;
        address[] memory safes = new address[](2);
        safes[0] = makeAddr("safe 0");
        safes[1] = makeAddr("safe 1");
        MultiChainDeclaredStatePlanScript script = new MultiChainDeclaredStatePlanScript(chainIds, safes);
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        vm.createDir(script.EXPECTED_STATE_DIR(), true);
        DeclaredState[] memory states = new DeclaredState[](2);
        for (uint256 i = 0; i < 2; i++) {
            Resource[] memory resources = new Resource[](1);
            resources[0] = kind.declaringSafe("root safe", safes[i]);
            script.setResources(i, resources);
            states[i] = DeclaredState({
                chainId: chainIds[i], rootSafe: safes[i], resources: resources, dataSources: new DataSource[](0)
            });
            vm.writeFile(path(script, chainIds[i], ".json"), "stale");
            vm.writeFile(path(script, chainIds[i], ".subgraph-sets.json"), "stale");
            vm.writeFile(path(script, chainIds[i], ".subgraph-sources.json"), "stale");
        }
        vm.chainId(chainIds[1]);
        assertEq(REGISTRY.code.length, 0);
        bytes32 found = REGISTRY.codehash;

        vm.expectRevert(
            abi.encodeWithSelector(
                LibMigrationRegistry.UnexpectedMigrationRegistryCodeHash.selector,
                LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_CODEHASH,
                found
            )
        );
        script.run();

        for (uint256 i = 0; i < 2; i++) {
            assertEq(vm.readFile(path(script, chainIds[i], ".json")), LibDeclaredState.expectedStateJson(states[i]));
            assertEq(
                vm.readFile(path(script, chainIds[i], ".subgraph-sets.json")),
                LibDeclaredState.subgraphObservationsJson(states[i])
            );
            assertEq(
                vm.readFile(path(script, chainIds[i], ".subgraph-sources.json")),
                LibDeclaredState.subgraphDataSourcesJson(states[i])
            );
        }
    }
}
