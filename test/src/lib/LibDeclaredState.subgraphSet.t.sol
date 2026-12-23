// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {
    Observation,
    ObservationForm,
    ObservationResult,
    SubgraphSetQuery
} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {SubgraphSourceVm} from "../../concrete/SubgraphSourceVm.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateSubgraphSetTest is Test {
    string internal constant SUBGRAPH = "test/fixture-subgraph/subgraph.json";
    uint256 internal constant INDEXED_BLOCK = 100;
    address internal constant WITH_SET = address(0x1234);
    address internal constant WITHOUT_SETS = address(0x5678);
    address internal constant NOT_INDEXED = address(0x9999);

    function fixtureQuery() internal pure returns (bytes memory) {
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "", collection: "things", filter: "", fields: new string[](0), onDataSource: false
            })
        );
    }

    function source(string memory path) internal returns (Vm) {
        return Vm(address(new SubgraphSourceVm(path)));
    }

    function unheldQuery() internal pure returns (bytes memory) {
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "", collection: "others", filter: "", fields: new string[](0), onDataSource: false
            })
        );
    }

    function externalSubgraphSet(Vm subgraphVm, address target, bytes memory request)
        external
        view
        returns (bool, bytes memory)
    {
        return LibDeclaredState.subgraphSet(
            subgraphVm,
            new DataSource[](0),
            Observation({form: ObservationForm.SubgraphSet, target: target, data: request})
        );
    }

    function externalObserve(Vm subgraphVm, Observation[] memory observations)
        external
        view
        returns (ObservationResult[] memory)
    {
        return LibDeclaredState.observe(subgraphVm, new DataSource[](0), observations);
    }

    function assertRefused(Vm subgraphVm, address target, bytes memory refusal) internal view {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, target, fixtureQuery());
        assertFalse(success);
        assertEq(returnData, refusal);
    }

    function assertSet(Vm subgraphVm, address target, bytes32[] memory expected) internal view {
        assertSet(subgraphVm, target, fixtureQuery(), expected);
    }

    function assertSet(Vm subgraphVm, address target, bytes memory request, bytes32[] memory expected) internal view {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, target, request);
        assertTrue(success);
        assertEq(returnData, abi.encode(expected));
    }

    function fixtureHints() internal pure returns (bytes32[] memory) {
        bytes32[] memory hints = new bytes32[](2);
        hints[0] = bytes32(uint256(1));
        hints[1] = bytes32(uint256(0xa2));
        return hints;
    }

    function testSubgraphSetWithoutASourceRefusesAsNotIndexed() external {
        assertRefused(
            source(""), WITH_SET, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, WITH_SET)
        );
    }

    function testSubgraphSetBehindThePinnedBlockRefuses() external {
        Vm subgraphVm = source(SUBGRAPH);
        vm.roll(INDEXED_BLOCK + 1);
        assertRefused(
            subgraphVm,
            WITH_SET,
            abi.encodeWithSelector(LibDeclaredState.SubgraphBehind.selector, INDEXED_BLOCK, INDEXED_BLOCK + 1)
        );
    }

    function testSubgraphSetAtThePinnedBlockReadsTheSet() external {
        Vm subgraphVm = source(SUBGRAPH);
        vm.roll(INDEXED_BLOCK);
        assertSet(subgraphVm, WITH_SET, fixtureHints());
    }

    function testSubgraphSetUnindexedTargetRefuses() external {
        assertRefused(
            source(SUBGRAPH),
            NOT_INDEXED,
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, NOT_INDEXED)
        );
    }

    function testSubgraphSetReadsTheKeyedHints() external {
        assertSet(source(SUBGRAPH), WITH_SET, fixtureHints());
    }

    function testSubgraphSetIndexedTargetWithoutSetsIsEmpty() external {
        assertSet(source(SUBGRAPH), WITHOUT_SETS, new bytes32[](0));
    }

    function testSubgraphSetMissingKeyUnderAnIndexedTargetIsEmpty() external {
        assertSet(source(SUBGRAPH), WITH_SET, unheldQuery(), new bytes32[](0));
    }

    function testObserveSubgraphSetRecordsTheSetKeyedByTheHashOfItsData() external {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.SubgraphSet, target: WITH_SET, data: fixtureQuery()});
        Vm subgraphVm = LibSubgraphSnapshotFile.write(
            "observe-set-read",
            block.number,
            LibSubgraphSnapshotFile.indexedTarget(WITH_SET),
            LibSubgraphSnapshotFile.set(WITH_SET, keccak256(observations[0].data), fixtureHints()),
            ""
        );
        ObservationResult[] memory results = this.externalObserve(subgraphVm, observations);
        assertEq(results.length, 1);
        assertEq(uint256(results[0].form), uint256(ObservationForm.SubgraphSet));
        assertEq(results[0].target, WITH_SET);
        assertEq(results[0].data, fixtureQuery());
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(fixtureHints()));
    }

    function testObserveSubgraphSetRecordsTheRefusal() external {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.SubgraphSet, target: NOT_INDEXED, data: fixtureQuery()});
        ObservationResult[] memory results = this.externalObserve(source(SUBGRAPH), observations);
        assertFalse(results[0].success);
        assertEq(
            results[0].returnData, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, NOT_INDEXED)
        );
    }
}
