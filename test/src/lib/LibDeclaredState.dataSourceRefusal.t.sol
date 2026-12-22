// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Observation, ObservationForm, ObservationResult} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {SubgraphSourceVm} from "../../concrete/SubgraphSourceVm.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateDataSourceRefusalTest is Test {
    uint256 internal constant INDEXED_BLOCK = 100;
    uint256 internal constant START_BLOCK = 50;
    address internal constant DECLARED = 0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9;
    address internal constant UNDECLARED = 0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A;
    bytes32 internal constant KEY = bytes32(uint256(0x5e7));

    function externalSubgraphSet(Vm subgraphVm, DataSource[] memory dataSources, address target, bytes32 key)
        external
        view
        returns (bool, bytes memory)
    {
        return LibDeclaredState.subgraphSet(subgraphVm, dataSources, target, key);
    }

    function externalObserve(Vm subgraphVm, DataSource[] memory dataSources, Observation[] memory observations)
        external
        view
        returns (ObservationResult[] memory)
    {
        return LibDeclaredState.observe(subgraphVm, dataSources, observations);
    }

    function declared() internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: DECLARED, startBlock: START_BLOCK});
        return dataSources;
    }

    function hints() internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](2);
        list[0] = bytes32(uint256(1));
        list[1] = bytes32(uint256(0xa2));
        return list;
    }

    function bothIndexed() internal pure returns (string memory) {
        return string.concat(LibSubgraphSnapshotFile.indexed(DECLARED), ",", LibSubgraphSnapshotFile.indexed(UNDECLARED));
    }

    function bothSets() internal pure returns (string memory) {
        return string.concat(
            LibSubgraphSnapshotFile.set(DECLARED, KEY, hints()),
            ",",
            LibSubgraphSnapshotFile.set(UNDECLARED, KEY, hints())
        );
    }

    function snapshot(string memory name, string memory indexedTargets, string memory dataSources)
        internal
        returns (Vm)
    {
        return LibSubgraphSnapshotFile.write(
            string.concat("data-source-refusal-", name), INDEXED_BLOCK, indexedTargets, bothSets(), dataSources
        );
    }

    function assertRefused(Vm subgraphVm, DataSource[] memory dataSources, address target, bytes memory refusal)
        internal
        view
    {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, dataSources, target, KEY);
        assertFalse(success);
        assertEq(returnData, refusal);
    }

    function assertHints(Vm subgraphVm, DataSource[] memory dataSources, address target) internal view {
        (bool success, bytes memory returnData) = this.externalSubgraphSet(subgraphVm, dataSources, target, KEY);
        assertTrue(success);
        assertEq(returnData, abi.encode(hints()));
    }

    function testDeclaredTargetTheDeploymentNeverRecordedRefusesAsNotDeployed() external {
        assertRefused(
            snapshot("not-deployed", bothIndexed(), ""),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.DataSourceNotDeployed.selector, DECLARED)
        );
    }

    function testDeclaredTargetRecordedFromAnotherBlockRefusesAsStartMismatch(uint64 indexedStartBlock) external {
        vm.assume(indexedStartBlock != START_BLOCK);
        assertRefused(
            snapshot(
                string.concat("start-mismatch-", vm.toString(indexedStartBlock)),
                bothIndexed(),
                LibSubgraphSnapshotFile.dataSource(DECLARED, indexedStartBlock, true)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(
                LibDeclaredState.DataSourceStartMismatch.selector, DECLARED, START_BLOCK, uint256(indexedStartBlock)
            )
        );
    }

    function testDeclaredTargetWithCodeAtItsStartRefusesAsStartsAfterCreation() external {
        assertRefused(
            snapshot(
                "starts-after-creation",
                bothIndexed(),
                LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK, false)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.DataSourceStartsAfterCreation.selector, DECLARED, START_BLOCK)
        );
    }

    function testDeclaredTargetRecordedCorrectlyButNotIndexedRefusesAsNotIndexed() external {
        assertRefused(
            snapshot(
                "correct-not-indexed",
                LibSubgraphSnapshotFile.indexed(UNDECLARED),
                LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK, true)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, DECLARED)
        );
    }

    function testDeclaredTargetRecordedCorrectlyAndIndexedReadsTheHints() external {
        assertHints(
            snapshot(
                "correct-indexed", bothIndexed(), LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK, true)
            ),
            declared(),
            DECLARED
        );
    }

    function testLaggingSnapshotRefusesAsBehindBeforeEachDataSourceReason() external {
        Vm notDeployed = snapshot("behind-not-deployed", "", "");
        Vm startMismatch =
            snapshot("behind-start-mismatch", "", LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK + 1, true));
        Vm startsAfterCreation = snapshot(
            "behind-starts-after-creation", "", LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK, false)
        );
        vm.roll(INDEXED_BLOCK + 1);
        bytes memory behind =
            abi.encodeWithSelector(LibDeclaredState.SubgraphBehind.selector, INDEXED_BLOCK, INDEXED_BLOCK + 1);
        assertRefused(notDeployed, declared(), DECLARED, behind);
        assertRefused(startMismatch, declared(), DECLARED, behind);
        assertRefused(startsAfterCreation, declared(), DECLARED, behind);
    }

    function testStartMismatchRefusesBeforeStartsAfterCreation() external {
        assertRefused(
            snapshot(
                "mismatch-before-after-creation",
                bothIndexed(),
                LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK + 1, false)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(
                LibDeclaredState.DataSourceStartMismatch.selector, DECLARED, START_BLOCK, START_BLOCK + 1
            )
        );
    }

    function testEachDataSourceReasonRefusesBeforeNotIndexed() external {
        string memory unindexed = LibSubgraphSnapshotFile.indexed(UNDECLARED);
        assertRefused(
            snapshot("unindexed-not-deployed", unindexed, ""),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.DataSourceNotDeployed.selector, DECLARED)
        );
        assertRefused(
            snapshot(
                "unindexed-start-mismatch",
                unindexed,
                LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK + 1, true)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(
                LibDeclaredState.DataSourceStartMismatch.selector, DECLARED, START_BLOCK, START_BLOCK + 1
            )
        );
        assertRefused(
            snapshot(
                "unindexed-starts-after-creation",
                unindexed,
                LibSubgraphSnapshotFile.dataSource(DECLARED, START_BLOCK, false)
            ),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.DataSourceStartsAfterCreation.selector, DECLARED, START_BLOCK)
        );
    }

    function testUndeclaredIndexedTargetReadsTheHintsWhateverTheDataSourcesHold() external {
        assertHints(
            snapshot(
                "undeclared-indexed", bothIndexed(), LibSubgraphSnapshotFile.dataSource(UNDECLARED, START_BLOCK, false)
            ),
            declared(),
            UNDECLARED
        );
    }

    function testUndeclaredUnindexedTargetRefusesAsNotIndexedWhateverTheDataSourcesHold() external {
        assertRefused(
            snapshot(
                "undeclared-unindexed",
                LibSubgraphSnapshotFile.indexed(DECLARED),
                LibSubgraphSnapshotFile.dataSource(UNDECLARED, START_BLOCK, true)
            ),
            declared(),
            UNDECLARED,
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, UNDECLARED)
        );
    }

    function testDeclaredTargetWithoutASourceRefusesAsNotIndexed() external {
        assertRefused(
            Vm(address(new SubgraphSourceVm(""))),
            declared(),
            DECLARED,
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, DECLARED)
        );
    }

    function testObserveRecordsTheDataSourceRefusalOfADeclaredTarget() external {
        Observation[] memory observations = new Observation[](2);
        observations[0] = Observation({form: ObservationForm.SubgraphSet, target: DECLARED, data: abi.encode(KEY)});
        observations[1] = Observation({form: ObservationForm.SubgraphSet, target: UNDECLARED, data: abi.encode(KEY)});
        ObservationResult[] memory results =
            this.externalObserve(snapshot("observe-not-deployed", bothIndexed(), ""), declared(), observations);
        assertFalse(results[0].success);
        assertEq(
            results[0].returnData, abi.encodeWithSelector(LibDeclaredState.DataSourceNotDeployed.selector, DECLARED)
        );
        assertTrue(results[1].success);
        assertEq(results[1].returnData, abi.encode(hints()));
    }
}
