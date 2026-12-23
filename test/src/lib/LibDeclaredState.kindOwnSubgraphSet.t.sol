// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Observation, ObservationResult, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockOwnSetResourceKind} from "../../concrete/MockOwnSetResourceKind.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateKindOwnSubgraphSetTest is Test {
    address internal constant LEDGER = address(0x4444);

    MockOwnSetResourceKind internal kind;

    function setUp() public {
        kind = new MockOwnSetResourceKind();
    }

    function externalObserve(Vm subgraphVm, DataSource[] memory dataSources, Observation[] memory observations)
        external
        view
        returns (ObservationResult[] memory)
    {
        return LibDeclaredState.observe(subgraphVm, dataSources, observations);
    }

    function underItsName() internal view returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: LEDGER, startBlock: 1, subgraph: kind.SUBGRAPH()});
        return dataSources;
    }

    function requestKey() internal view returns (bytes32) {
        return keccak256(kind.observe(abi.encode(LEDGER))[0].data);
    }

    function words() internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](4);
        list[0] = keccak256("entry one");
        list[1] = bytes32(uint256(100));
        list[2] = keccak256("entry two");
        list[3] = bytes32(uint256(200));
        return list;
    }

    /// What the kind's `plan` was handed for its set.
    function planned(Vm subgraphVm, DataSource[] memory dataSources) internal view returns (bool, bytes memory) {
        bytes memory data = abi.encode(LEDGER);
        PlannedCall[] memory calls = kind.plan(
            address(0x5AFE),
            bytes32(0),
            "ledger",
            data,
            new bytes[](0),
            this.externalObserve(subgraphVm, dataSources, kind.observe(data))
        );
        return abi.decode(calls[0].data, (bool, bytes));
    }

    function testPlanReceivesTheWordsHeldUnderTheKindsOwnRequestKey() external {
        Vm subgraphVm = LibSubgraphSnapshotFile.write(
            "kind-own-set-held",
            block.number,
            LibSubgraphSnapshotFile.indexedTarget(LEDGER),
            LibSubgraphSnapshotFile.set(LEDGER, requestKey(), words()),
            "",
            LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), LibSubgraphSnapshotFile.dataSource(LEDGER, 1, true))
        );
        (bool success, bytes memory returnData) = planned(subgraphVm, underItsName());
        assertTrue(success);
        assertEq(returnData, abi.encode(words()));
    }

    function testPlanReceivesAnEmptyListWhenNoSetIsHeldUnderTheRequestKey() external {
        Vm subgraphVm = LibSubgraphSnapshotFile.write(
            "kind-own-set-other-key",
            block.number,
            LibSubgraphSnapshotFile.indexedTarget(LEDGER),
            LibSubgraphSnapshotFile.set(LEDGER, keccak256("another request"), words()),
            "",
            LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), LibSubgraphSnapshotFile.dataSource(LEDGER, 1, true))
        );
        (bool success, bytes memory returnData) = planned(subgraphVm, underItsName());
        assertTrue(success);
        assertEq(returnData, abi.encode(new bytes32[](0)));
    }

    function testPlanReceivesAbsenceNotIndexedWhenTheTargetIsNotIndexed() external {
        Vm subgraphVm = LibSubgraphSnapshotFile.write(
            "kind-own-set-not-indexed", block.number, "", LibSubgraphSnapshotFile.set(LEDGER, requestKey(), words()), ""
        );
        (bool success, bytes memory returnData) = planned(subgraphVm, new DataSource[](0));
        assertFalse(success);
        assertEq(returnData, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, LEDGER));
    }
}
