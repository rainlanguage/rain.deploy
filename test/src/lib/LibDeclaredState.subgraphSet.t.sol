// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Observation, ObservationForm, ObservationResult} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {SubgraphSourceVm} from "../../concrete/SubgraphSourceVm.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateSubgraphSetTest is Test {
    string internal constant SUBGRAPH = "test/fixture-subgraph/subgraph.json";
    uint256 internal constant INDEXED_BLOCK = 100;
    address internal constant WITH_SET = address(0x1234);
    address internal constant WITHOUT_SETS = address(0x5678);
    address internal constant NOT_INDEXED = address(0x9999);
    bytes32 internal constant KEY = bytes32(uint256(0x5e7));

    function source(string memory path) internal returns (Vm) {
        return Vm(address(new SubgraphSourceVm(path)));
    }

    function externalSubgraphSet(Vm subgraphVm, address target, bytes32 key)
        external
        view
        returns (bool, bytes memory)
    {
        return LibDeclaredState.subgraphSet(subgraphVm, new DataSource[](0), target, key);
    }

    function externalObserve(Vm subgraphVm, Observation[] memory observations)
        external
        view
        returns (ObservationResult[] memory)
    {
        return LibDeclaredState.observe(subgraphVm, new DataSource[](0), observations);
    }

    function assertRefused(Vm subgraphVm, address target, bytes32 key, bytes memory refusal) internal view {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, target, key);
        assertFalse(success);
        assertEq(returnData, refusal);
    }

    function assertSet(Vm subgraphVm, address target, bytes32 key, bytes32[] memory expected) internal view {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, target, key);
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
            source(""), WITH_SET, KEY, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, WITH_SET)
        );
    }

    function testSubgraphSetBehindThePinnedBlockRefuses() external {
        Vm subgraphVm = source(SUBGRAPH);
        vm.roll(INDEXED_BLOCK + 1);
        assertRefused(
            subgraphVm,
            WITH_SET,
            KEY,
            abi.encodeWithSelector(LibDeclaredState.SubgraphBehind.selector, INDEXED_BLOCK, INDEXED_BLOCK + 1)
        );
    }

    function testSubgraphSetAtThePinnedBlockReadsTheSet() external {
        Vm subgraphVm = source(SUBGRAPH);
        vm.roll(INDEXED_BLOCK);
        assertSet(subgraphVm, WITH_SET, KEY, fixtureHints());
    }

    function testSubgraphSetUnindexedTargetRefuses() external {
        assertRefused(
            source(SUBGRAPH),
            NOT_INDEXED,
            KEY,
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, NOT_INDEXED)
        );
    }

    function testSubgraphSetReadsTheKeyedHints() external {
        assertSet(source(SUBGRAPH), WITH_SET, KEY, fixtureHints());
    }

    function testSubgraphSetIndexedTargetWithoutSetsIsEmpty() external {
        assertSet(source(SUBGRAPH), WITHOUT_SETS, KEY, new bytes32[](0));
    }

    function testSubgraphSetMissingKeyUnderAnIndexedTargetIsEmpty() external {
        assertSet(source(SUBGRAPH), WITH_SET, bytes32(uint256(0x5e8)), new bytes32[](0));
    }

    function testObserveSubgraphSetRecordsTheSetKeyedByTheHashOfItsData() external {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.SubgraphSet, target: WITH_SET, data: abi.encode(KEY)});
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
        assertEq(results[0].data, abi.encode(KEY));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(fixtureHints()));
    }

    function testObserveSubgraphSetRecordsTheRefusal() external {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.SubgraphSet, target: NOT_INDEXED, data: abi.encode(KEY)});
        ObservationResult[] memory results = this.externalObserve(source(SUBGRAPH), observations);
        assertFalse(results[0].success);
        assertEq(
            results[0].returnData, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, NOT_INDEXED)
        );
    }
}
