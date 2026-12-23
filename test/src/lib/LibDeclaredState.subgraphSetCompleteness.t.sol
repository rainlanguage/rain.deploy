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
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateSubgraphSetCompletenessTest is Test {
    uint256 internal constant INDEXED_BLOCK = 100;
    uint256 internal constant START = 40;
    address internal constant TARGET = address(0x1234);
    address internal constant OTHER_TARGET = address(0x5678);
    string internal constant NAME = "ledger";
    string internal constant OTHER_NAME = "registry";

    function request(string memory subgraph, bool onDataSource) internal pure returns (Observation memory) {
        return Observation({
            form: ObservationForm.SubgraphSet,
            target: TARGET,
            data: abi.encode(
                SubgraphSetQuery({
                    subgraph: subgraph,
                    collection: "things",
                    filter: "",
                    fields: new string[](0),
                    onDataSource: onDataSource
                })
            )
        });
    }

    function hints() internal pure returns (bytes32[] memory) {
        bytes32[] memory held = new bytes32[](2);
        held[0] = bytes32(uint256(1));
        held[1] = bytes32(uint256(0xa2));
        return held;
    }

    function heldSet(Observation memory asked) internal pure returns (string memory) {
        return LibSubgraphSnapshotFile.set(TARGET, keccak256(asked.data), hints());
    }

    function indexed(address target) internal pure returns (string memory) {
        return LibSubgraphSnapshotFile.indexedTarget(target);
    }

    function entry(address target, uint256 startBlock, bool indexedFromCreation)
        internal
        pure
        returns (string memory)
    {
        return LibSubgraphSnapshotFile.dataSource(target, startBlock, indexedFromCreation);
    }

    function under(string memory subgraph, string memory entries) internal pure returns (string memory) {
        return LibSubgraphSnapshotFile.subgraph(subgraph, entries);
    }

    function declared(address target, string memory subgraph) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: target, startBlock: START, subgraph: subgraph});
        return dataSources;
    }

    /// `TARGET` is indexed and holds a sound entry unnamed and under both names, as `OTHER_TARGET` does under `NAME`.
    function everyEntryHeld(string memory file, Observation memory asked) internal returns (Vm) {
        return LibSubgraphSnapshotFile.write(
            file,
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            string.concat(
                under(NAME, string.concat(entry(TARGET, START, true), ",", entry(OTHER_TARGET, START, true))),
                ",",
                under(OTHER_NAME, entry(TARGET, START, true))
            )
        );
    }

    function assertSet(Vm source, DataSource[] memory dataSources, Observation memory asked) internal view {
        (bool success, bytes memory returnData) = LibDeclaredState.subgraphSet(source, dataSources, asked);
        assertTrue(success);
        assertEq(returnData, abi.encode(hints()));
    }

    function assertRefused(Vm source, DataSource[] memory dataSources, Observation memory asked, bytes memory refusal)
        internal
        view
    {
        (bool success, bytes memory returnData) = LibDeclaredState.subgraphSet(source, dataSources, asked);
        assertFalse(success);
        assertEq(returnData, refusal);
    }

    function notIndexed() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, TARGET);
    }

    function notInSnapshot() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.DataSourceNotInSnapshot.selector, TARGET);
    }

    function startMismatch() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.DataSourceStartMismatch.selector, TARGET, START, START + 1);
    }

    function startsAfterCreation() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.DataSourceStartsAfterCreation.selector, TARGET, START);
    }

    function testUnnamedRequestAnsweredByItsDataSourcePassesOnItsEntryWithItsTargetAbsentFromIndexed() external {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-unnamed-pass", INDEXED_BLOCK, "", heldSet(asked), entry(TARGET, START, true), ""
        );
        assertSet(source, declared(TARGET, ""), asked);
    }

    function testUnnamedRequestAnsweredByItsDataSourceIsNotInSnapshotWhenItsEntryIsHeldOnlyUnderAName() external {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-unnamed-not-in-snapshot",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(OTHER_TARGET, START, true),
            under(NAME, entry(TARGET, START, true))
        );
        assertRefused(source, declared(TARGET, ""), asked, notInSnapshot());
    }

    function testUnnamedRequestAnsweredByItsDataSourceIsAStartMismatchOnTheUnnamedEntryOfItsTarget() external {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-unnamed-start-mismatch",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START + 1, true),
            under(NAME, entry(TARGET, START, true))
        );
        assertRefused(source, declared(TARGET, ""), asked, startMismatch());
    }

    function testUnnamedRequestAnsweredByItsDataSourceStartsAfterCreationOnTheUnnamedEntryOfItsTarget() external {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-unnamed-starts-after-creation",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, false),
            under(NAME, entry(TARGET, START, true))
        );
        assertRefused(source, declared(TARGET, ""), asked, startsAfterCreation());
    }

    function namedPasses(string memory file, bool onDataSource) internal {
        Observation memory asked = request(NAME, onDataSource);
        Vm source = LibSubgraphSnapshotFile.write(
            file, INDEXED_BLOCK, "", heldSet(asked), "", under(NAME, entry(TARGET, START, true))
        );
        assertSet(source, declared(TARGET, NAME), asked);
    }

    function testNamedRequestAnsweredByItsDataSourcePassesOnTheEntryUnderItsNameWithItsTargetAbsentFromIndexed()
        external
    {
        namedPasses("completeness-named-pass", false);
        namedPasses("completeness-named-pass-following", true);
    }

    function namedNotInSnapshot(string memory file, bool onDataSource) internal {
        Observation memory asked = request(NAME, onDataSource);
        Vm source = LibSubgraphSnapshotFile.write(
            file,
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            string.concat(
                under(NAME, entry(OTHER_TARGET, START, true)), ",", under(OTHER_NAME, entry(TARGET, START, true))
            )
        );
        assertRefused(source, declared(TARGET, NAME), asked, notInSnapshot());
    }

    function testNamedRequestAnsweredByItsDataSourceIsNotInSnapshotWhenItsEntryIsHeldUnnamedAndUnderAnotherName()
        external
    {
        namedNotInSnapshot("completeness-named-not-in-snapshot", false);
        namedNotInSnapshot("completeness-named-not-in-snapshot-following", true);
    }

    function testNamedRequestAnsweredByItsDataSourceIsNotInSnapshotWhenTheFileHoldsNoSubgraphOfItsName() external {
        Observation memory asked = request(NAME, false);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-named-no-subgraph",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            ""
        );
        assertRefused(source, declared(TARGET, NAME), asked, notInSnapshot());
    }

    function namedStartMismatch(string memory file, bool onDataSource) internal {
        Observation memory asked = request(NAME, onDataSource);
        Vm source = LibSubgraphSnapshotFile.write(
            file,
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            string.concat(
                under(NAME, entry(TARGET, START + 1, true)), ",", under(OTHER_NAME, entry(TARGET, START, true))
            )
        );
        assertRefused(source, declared(TARGET, NAME), asked, startMismatch());
    }

    function testNamedRequestAnsweredByItsDataSourceIsAStartMismatchOnTheEntryUnderItsName() external {
        namedStartMismatch("completeness-named-start-mismatch", false);
        namedStartMismatch("completeness-named-start-mismatch-following", true);
    }

    function namedStartsAfterCreation(string memory file, bool onDataSource) internal {
        Observation memory asked = request(NAME, onDataSource);
        Vm source = LibSubgraphSnapshotFile.write(
            file,
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            string.concat(
                under(NAME, entry(TARGET, START, false)), ",", under(OTHER_NAME, entry(TARGET, START, true))
            )
        );
        assertRefused(source, declared(TARGET, NAME), asked, startsAfterCreation());
    }

    function testNamedRequestAnsweredByItsDataSourceStartsAfterCreationOnTheEntryUnderItsName() external {
        namedStartsAfterCreation("completeness-named-starts-after-creation", false);
        namedStartsAfterCreation("completeness-named-starts-after-creation-following", true);
    }

    function testNamedRequestWithoutAnyDataSourceRefusesAsNotIndexedThoughItsTargetIsIndexed() external {
        Observation memory asked = request(NAME, true);
        assertRefused(
            everyEntryHeld("completeness-named-undeclared", asked), new DataSource[](0), asked, notIndexed()
        );
    }

    function testNamedRequestOnATargetDeclaredUnderAnotherNameRefusesAsNotIndexed() external {
        Observation memory asked = request(NAME, true);
        assertRefused(
            everyEntryHeld("completeness-named-other-name", asked), declared(TARGET, OTHER_NAME), asked, notIndexed()
        );
    }

    function testNamedRequestOnATargetDeclaredWithoutANameRefusesAsNotIndexed() external {
        Observation memory asked = request(NAME, true);
        assertRefused(everyEntryHeld("completeness-named-unnamed", asked), declared(TARGET, ""), asked, notIndexed());
    }

    function testNamedRequestWhoseNameIsDeclaredForAnotherTargetRefusesAsNotIndexed() external {
        Observation memory asked = request(NAME, true);
        assertRefused(
            everyEntryHeld("completeness-named-other-target", asked), declared(OTHER_TARGET, NAME), asked, notIndexed()
        );
    }

    function testUnnamedRequestNotFollowingDataSourcesPassesOnTheIndexedListWhateverItsTargetsEntryHolds() external {
        Observation memory asked = request("", false);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-plain-indexed",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            entry(TARGET, START + 1, false),
            ""
        );
        assertSet(source, declared(TARGET, ""), asked);
    }

    function testUnnamedRequestNotFollowingDataSourcesRefusesAsNotIndexedThoughItsTargetsEntryIsSound() external {
        Observation memory asked = request("", false);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-plain-not-indexed",
            INDEXED_BLOCK,
            indexed(OTHER_TARGET),
            heldSet(asked),
            entry(TARGET, START, true),
            ""
        );
        assertRefused(source, declared(TARGET, ""), asked, notIndexed());
    }

    function testUnnamedRequestOnATargetDeclaredOnlyUnderANamePassesOnTheIndexedListWhateverTheNamedEntryHolds()
        external
    {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-named-only-indexed",
            INDEXED_BLOCK,
            indexed(TARGET),
            heldSet(asked),
            "",
            under(NAME, entry(TARGET, START + 1, false))
        );
        assertSet(source, declared(TARGET, NAME), asked);
    }

    function testUnnamedRequestOnATargetDeclaredOnlyUnderANameRefusesAsNotIndexedThoughTheNamedEntryIsSound()
        external
    {
        Observation memory asked = request("", true);
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-named-only-not-indexed",
            INDEXED_BLOCK,
            indexed(OTHER_TARGET),
            heldSet(asked),
            "",
            under(NAME, entry(TARGET, START, true))
        );
        assertRefused(source, declared(TARGET, NAME), asked, notIndexed());
    }

    function underBoth() internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: TARGET, startBlock: START, subgraph: ""});
        dataSources[1] = DataSource({target: TARGET, startBlock: START, subgraph: NAME});
        return dataSources;
    }

    function bothRequests() internal pure returns (Observation[] memory) {
        Observation[] memory observations = new Observation[](2);
        observations[0] = request("", true);
        observations[1] = request(NAME, false);
        return observations;
    }

    function testObserveOnATargetDeclaredUnderTwoSubgraphsPassesTheUnnamedRequestAndRefusesTheNamedOnItsOwnEntry()
        external
    {
        Observation[] memory observations = bothRequests();
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-both-named-refused",
            INDEXED_BLOCK,
            "",
            heldSet(observations[0]),
            entry(TARGET, START, true),
            under(NAME, entry(TARGET, START, false))
        );
        ObservationResult[] memory results = LibDeclaredState.observe(source, underBoth(), observations);
        assertEq(results.length, 2);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(hints()));
        assertFalse(results[1].success);
        assertEq(results[1].returnData, startsAfterCreation());
    }

    function testObserveOnATargetDeclaredUnderTwoSubgraphsPassesTheNamedRequestAndRefusesTheUnnamedOnItsOwnEntry()
        external
    {
        Observation[] memory observations = bothRequests();
        Vm source = LibSubgraphSnapshotFile.write(
            "completeness-both-unnamed-refused",
            INDEXED_BLOCK,
            "",
            heldSet(observations[1]),
            entry(TARGET, START + 1, true),
            under(NAME, entry(TARGET, START, true))
        );
        ObservationResult[] memory results = LibDeclaredState.observe(source, underBoth(), observations);
        assertEq(results.length, 2);
        assertFalse(results[0].success);
        assertEq(results[0].returnData, startMismatch());
        assertTrue(results[1].success);
        assertEq(results[1].returnData, abi.encode(hints()));
    }
}
