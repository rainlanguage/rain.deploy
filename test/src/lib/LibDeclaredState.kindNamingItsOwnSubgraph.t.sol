// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Observation, ObservationForm, Resource, SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockOwnSetResourceKind} from "../../concrete/MockOwnSetResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStateKindNamingItsOwnSubgraphTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant LEDGER = address(0x4444);
    uint256 internal constant INDEXED_BLOCK = 100;
    uint256 internal constant START = 30;
    uint256 internal constant OWN_START = 21;

    MockOwnSetResourceKind internal kind;
    MockObservationEchoResourceKind internal echoKind;
    MockPlannedCallsResourceKind internal safeKind;

    function setUp() public {
        kind = new MockOwnSetResourceKind();
        echoKind = new MockObservationEchoResourceKind();
        safeKind = new MockPlannedCallsResourceKind();
    }

    function externalPlan(Vm source, DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(source, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function ledgerState(DataSource[] memory dataSources) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = kind.resource("ledger", LEDGER);
        resources[1] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        return
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources});
    }

    function under(string memory subgraph) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: LEDGER, startBlock: START, subgraph: subgraph});
        return dataSources;
    }

    function requestKey() internal view returns (bytes32) {
        return keccak256(abi.encode(kind.query(LEDGER)));
    }

    function words() internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](4);
        list[0] = keccak256("entry one");
        list[1] = bytes32(uint256(100));
        list[2] = keccak256("entry two");
        list[3] = bytes32(uint256(200));
        return list;
    }

    function soundEntry() internal pure returns (string memory) {
        return LibSubgraphSnapshotFile.dataSource(LEDGER, START, true);
    }

    /// The ledger is indexed, its words are held, and its entry is sound unnamed, under the kind's name and another.
    function everyEntryHeld(string memory file) internal returns (Vm) {
        return LibSubgraphSnapshotFile.write(
            file,
            INDEXED_BLOCK,
            LibSubgraphSnapshotFile.indexedTarget(LEDGER),
            LibSubgraphSnapshotFile.set(LEDGER, requestKey(), words()),
            soundEntry(),
            string.concat(
                LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), soundEntry()),
                ",",
                LibSubgraphSnapshotFile.subgraph("registry", soundEntry())
            )
        );
    }

    /// What the engine handed the kind's `plan` for its set.
    function handed(Vm source, DataSource[] memory dataSources) internal view returns (bool, bytes memory) {
        DeclaredStatePlan memory planned = this.externalPlan(source, ledgerState(dataSources));
        assertEq(planned.calls.length, 1);
        return abi.decode(planned.calls[0].data, (bool, bytes));
    }

    function assertHandedNotIndexed(Vm source, DataSource[] memory dataSources) internal view {
        (bool success, bytes memory returnData) = handed(source, dataSources);
        assertFalse(success);
        assertEq(returnData, abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, LEDGER));
    }

    function testKindNamingItsOwnSubgraphIsHandedTheWordsHeldUnderItsRequestKeyWhenDeclaredUnderThatName() external {
        Vm source = LibSubgraphSnapshotFile.write(
            "kind-naming-subgraph-words",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(LEDGER, requestKey(), words()),
            "",
            LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), soundEntry())
        );
        (bool success, bytes memory returnData) = handed(source, under(kind.SUBGRAPH()));
        assertTrue(success);
        assertEq(returnData, abi.encode(words()));
    }

    function testKindNamingItsOwnSubgraphIsHandedAnEmptyListWhenNoSetIsHeldUnderItsRequestKey() external {
        Vm source = LibSubgraphSnapshotFile.write(
            "kind-naming-subgraph-other-key",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(LEDGER, keccak256("another request"), words()),
            "",
            LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), soundEntry())
        );
        (bool success, bytes memory returnData) = handed(source, under(kind.SUBGRAPH()));
        assertTrue(success);
        assertEq(returnData, abi.encode(new bytes32[](0)));
    }

    function testKindNamingItsOwnSubgraphIsHandedAbsenceNotIndexedWithoutAnyDataSource() external {
        assertHandedNotIndexed(everyEntryHeld("kind-naming-subgraph-undeclared"), new DataSource[](0));
    }

    function testKindNamingItsOwnSubgraphIsHandedAbsenceNotIndexedWhenItsTargetIsDeclaredWithoutAName() external {
        assertHandedNotIndexed(everyEntryHeld("kind-naming-subgraph-unnamed"), under(""));
    }

    function testKindNamingItsOwnSubgraphIsHandedAbsenceNotIndexedWhenItsTargetIsDeclaredUnderAnotherName() external {
        assertHandedNotIndexed(everyEntryHeld("kind-naming-subgraph-other-name"), under("registry"));
    }

    function testContractTheDeployReposOwnDeploymentIndexesAlsoCarriesASetFromTheSubgraphItsKindNames() external {
        Observation[] memory own = new Observation[](1);
        own[0] = Observation({
            form: ObservationForm.SubgraphSet,
            target: LEDGER,
            data: abi.encode(
                SubgraphSetQuery({
                    subgraph: "", collection: "roleGrants", filter: "", fields: new string[](0), onDataSource: true
                })
            )
        });
        DeclaredState memory declared = ledgerState(new DataSource[](2));
        declared.dataSources[0] = DataSource({target: LEDGER, startBlock: OWN_START, subgraph: ""});
        declared.dataSources[1] = DataSource({target: LEDGER, startBlock: START, subgraph: kind.SUBGRAPH()});
        declared.resources = new Resource[](3);
        declared.resources[0] = echoKind.resource("roles", own);
        declared.resources[1] = kind.resource("ledger", LEDGER);
        declared.resources[2] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        Vm source = LibSubgraphSnapshotFile.write(
            "kind-naming-subgraph-two-subgraphs",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(LEDGER, requestKey(), words()),
            LibSubgraphSnapshotFile.dataSource(LEDGER, OWN_START, true),
            LibSubgraphSnapshotFile.subgraph(kind.SUBGRAPH(), soundEntry())
        );
        DeclaredStatePlan memory planned = this.externalPlan(source, declared);
        assertEq(planned.calls.length, 2);
        assertEq(
            planned.calls[0].data,
            abi.encode(
                ROOT_SAFE, LibDeclaredState.expectedStateHash(declared), own[0].data, true, abi.encode(new bytes32[](0))
            )
        );
        assertEq(planned.calls[1].data, abi.encode(true, abi.encode(words())));
    }
}
