// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationForm, Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../../src/abstract/DeclaredStates.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {GivenStatesDeclaredStatePlanScript} from "../../concrete/GivenStatesDeclaredStatePlanScript.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";

/// Each test declares its own chain ids, so no two tests share a file.
contract DeclaredStatePlanScriptWriteSubgraphObservationsTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    MockObservationEchoResourceKind internal kind;

    function setUp() public {
        kind = new MockObservationEchoResourceKind();
    }

    function path(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view returns (string memory) {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), ".subgraph-sets.json");
    }

    function setTarget(uint256 chainId) internal pure returns (address) {
        return address(uint160(chainId));
    }

    function setKey(uint256 chainId) internal pure returns (bytes32) {
        return keccak256(abi.encode(chainId));
    }

    /// A chain reading one subgraph set no other chain reads.
    function readingState(uint256 chainId, address rootSafe) internal view returns (DeclaredState memory) {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.SubgraphSet, target: setTarget(chainId), data: abi.encode(setKey(chainId))
        });
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("set", observations);
        return DeclaredState({chainId: chainId, rootSafe: rootSafe, resources: resources});
    }

    function three(DeclaredState memory a, DeclaredState memory b, DeclaredState memory c)
        internal
        pure
        returns (DeclaredState[] memory)
    {
        DeclaredState[] memory states = new DeclaredState[](3);
        states[0] = a;
        states[1] = b;
        states[2] = c;
        return states;
    }

    function planScript(DeclaredState[] memory states) internal returns (GivenStatesDeclaredStatePlanScript) {
        GivenStatesDeclaredStatePlanScript script = new GivenStatesDeclaredStatePlanScript(states);
        vm.createDir(script.EXPECTED_STATE_DIR(), true);
        for (uint256 i = 0; i < states.length; i++) {
            if (vm.exists(path(script, states[i].chainId))) vm.removeFile(path(script, states[i].chainId));
        }
        return script;
    }

    function assertOwnSetWritten(GivenStatesDeclaredStatePlanScript script, uint256 chainId) internal view {
        assertEq(
            vm.readFile(path(script, chainId)),
            string.concat(
                "[{\"target\":\"",
                vm.toString(setTarget(chainId)),
                "\",\"key\":\"",
                vm.toString(setKey(chainId)),
                "\",\"kind\":\"mock-observation-echo\"}]"
            )
        );
    }

    function testWriteSubgraphObservationsWritesEachDeclaredChainItsOwnSetsFromAnUndeclaredChain() external {
        GivenStatesDeclaredStatePlanScript script = planScript(
            three(readingState(9501, ROOT_SAFE), readingState(9502, ROOT_SAFE), readingState(9503, ROOT_SAFE))
        );
        vm.chainId(9599);
        script.writeSubgraphObservations();
        assertOwnSetWritten(script, 9501);
        assertOwnSetWritten(script, 9502);
        assertOwnSetWritten(script, 9503);
    }

    function testWriteSubgraphObservationsWritesAnEmptyListForAChainReadingNoSets() external {
        GivenStatesDeclaredStatePlanScript script = planScript(
            three(
                readingState(9601, ROOT_SAFE),
                DeclaredState({chainId: 9602, rootSafe: ROOT_SAFE, resources: new Resource[](0)}),
                readingState(9603, ROOT_SAFE)
            )
        );
        script.writeSubgraphObservations();
        assertOwnSetWritten(script, 9601);
        assertEq(vm.readFile(path(script, 9602)), "[]");
        assertOwnSetWritten(script, 9603);
    }

    function testWriteSubgraphObservationsRefusesADuplicateChainBeforeWriting() external {
        GivenStatesDeclaredStatePlanScript script = planScript(
            three(readingState(9701, ROOT_SAFE), readingState(9702, ROOT_SAFE), readingState(9701, ROOT_SAFE))
        );
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.DuplicateDeclaredStateForChain.selector, 9701));
        script.writeSubgraphObservations();
        assertFalse(vm.exists(path(script, 9701)));
        assertFalse(vm.exists(path(script, 9702)));
    }

    function testRunWritesEveryDeclaredChainsSubgraphObservationsBeforeThePlanRefuses() external {
        GivenStatesDeclaredStatePlanScript script = planScript(
            three(readingState(9801, ROOT_SAFE), readingState(9802, address(0)), readingState(9803, ROOT_SAFE))
        );
        vm.chainId(9802);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        script.run();
        assertOwnSetWritten(script, 9801);
        assertOwnSetWritten(script, 9802);
        assertOwnSetWritten(script, 9803);
    }
}
