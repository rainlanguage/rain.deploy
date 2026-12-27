// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    Observation,
    ObservationForm,
    PlannedCall,
    Resource,
    SubgraphSetQuery
} from "../../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../../src/abstract/DeclaredStates.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {GivenStatesDeclaredStatePlanScript} from "../../concrete/GivenStatesDeclaredStatePlanScript.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

/// Each test declares its own chain ids, so no two tests share a file.
contract DeclaredStatePlanScriptWriteSubgraphObservationsTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    MockPlannedCallsResourceKind internal callsKind;
    MockObservationEchoResourceKind internal kind;

    function setUp() public {
        LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        callsKind = new MockPlannedCallsResourceKind();
        kind = new MockObservationEchoResourceKind();
    }

    function path(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view returns (string memory) {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), ".subgraph-sets.json");
    }

    function setTarget(uint256 chainId) internal pure returns (address) {
        return vm.addr(chainId);
    }

    function setKey(uint256 chainId) internal pure returns (bytes32) {
        return keccak256(abi.encode(setQuery(chainId)));
    }

    function setQuery(uint256 chainId) internal pure returns (SubgraphSetQuery memory) {
        string[] memory fields = new string[](1);
        fields[0] = "entryId";
        return SubgraphSetQuery({
            subgraph: "",
            collection: "ledgerEntries",
            filter: string.concat("chain: ", vm.toString(chainId)),
            fields: fields,
            onDataSource: true
        });
    }

    /// One subgraph set no other chain reads.
    function ownSet(uint256 chainId) internal view returns (Resource[] memory) {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.SubgraphSet, target: setTarget(chainId), data: abi.encode(setQuery(chainId))
        });
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("set", observations);
        return resources;
    }

    function planScript() internal returns (GivenStatesDeclaredStatePlanScript) {
        GivenStatesDeclaredStatePlanScript script = new GivenStatesDeclaredStatePlanScript();
        vm.createDir(script.EXPECTED_STATE_DIR(), true);
        return script;
    }

    function declare(
        GivenStatesDeclaredStatePlanScript script,
        uint256 chainId,
        address rootSafe,
        Resource[] memory resources
    ) internal {
        if (vm.exists(path(script, chainId))) vm.removeFile(path(script, chainId));
        script.declare(chainId, rootSafe, resources);
    }

    function assertOwnSetWritten(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view {
        assertEq(
            vm.readFile(path(script, chainId)),
            string.concat(
                "[{\"target\":\"",
                vm.toString(setTarget(chainId)),
                "\",\"key\":\"",
                vm.toString(setKey(chainId)),
                "\",\"subgraph\":\"\",\"declared\":false,\"collection\":\"ledgerEntries\",\"filter\":\"chain: ",
                vm.toString(chainId),
                "\",\"fields\":[\"entryId\"]}]"
            )
        );
    }

    function testWriteSubgraphObservationsWritesEachDeclaredChainItsOwnSetsFromAnUndeclaredChain() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9501, ROOT_SAFE, ownSet(9501));
        declare(script, 9502, ROOT_SAFE, ownSet(9502));
        declare(script, 9503, ROOT_SAFE, ownSet(9503));
        vm.chainId(9599);
        script.writeSubgraphObservations();
        assertOwnSetWritten(script, 9501);
        assertOwnSetWritten(script, 9502);
        assertOwnSetWritten(script, 9503);
    }

    function testWriteSubgraphObservationsWritesAnEmptyListForAChainReadingNoSets() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9601, ROOT_SAFE, ownSet(9601));
        declare(script, 9602, ROOT_SAFE, new Resource[](0));
        declare(script, 9603, ROOT_SAFE, ownSet(9603));
        script.writeSubgraphObservations();
        assertOwnSetWritten(script, 9601);
        assertEq(vm.readFile(path(script, 9602)), "[]");
        assertOwnSetWritten(script, 9603);
    }

    function testWriteSubgraphObservationsRefusesADuplicateChainBeforeWriting() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9701, ROOT_SAFE, ownSet(9701));
        declare(script, 9702, ROOT_SAFE, ownSet(9702));
        declare(script, 9701, ROOT_SAFE, ownSet(9701));
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.DuplicateDeclaredStateForChain.selector, 9701));
        script.writeSubgraphObservations();
        assertFalse(vm.exists(path(script, 9701)));
        assertFalse(vm.exists(path(script, 9702)));
    }

    /// Checked first, so the plan refuses before it observes.
    function checkedOwnSet(uint256 chainId, string memory reason) internal view returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](3);
        resources[0] = callsKind.resource("checked", reason, new PlannedCall[](0));
        resources[1] = ownSet(chainId)[0];
        resources[2] = callsKind.declaringSafe("root safe", ROOT_SAFE);
        return resources;
    }

    function testRunWritesEveryDeclaredChainsSubgraphObservationsBeforeThePlanRefuses() external {
        GivenStatesDeclaredStatePlanScript script = planScript();
        declare(script, 9801, ROOT_SAFE, checkedOwnSet(9801, ""));
        declare(script, 9802, ROOT_SAFE, checkedOwnSet(9802, "refused"));
        declare(script, 9803, ROOT_SAFE, checkedOwnSet(9803, ""));
        vm.chainId(9802);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "checked", "refused"));
        script.run();
        assertOwnSetWritten(script, 9801);
        assertOwnSetWritten(script, 9802);
        assertOwnSetWritten(script, 9803);
    }
}
