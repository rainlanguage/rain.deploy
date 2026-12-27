// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Observation, ObservationForm, Resource, SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStatePlanOneContractUnderSeveralSubgraphsTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant TARGET = address(0x1234);
    uint256 internal constant INDEXED_BLOCK = 100;
    uint256 internal constant OWN_START = 40;
    uint256 internal constant NAMED_START = 47;
    string internal constant NAME = "ledger";

    MockObservationEchoResourceKind internal echoKind;
    MockPlannedCallsResourceKind internal safeKind;

    function setUp() public {
        echoKind = new MockObservationEchoResourceKind();
        safeKind = new MockPlannedCallsResourceKind();
    }

    function externalPlan(Vm source, DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(source, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function rootSafeAlone(DataSource[] memory dataSources) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        return
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources});
    }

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

    /// `TARGET` under the deploy repo's own deployment and under `NAME`, read by one request each.
    function underBoth() internal view returns (DeclaredState memory) {
        Observation[] memory observations = new Observation[](2);
        observations[0] = request("", true);
        observations[1] = request(NAME, false);
        Resource[] memory resources = new Resource[](2);
        resources[0] = echoKind.resource("echo", observations);
        resources[1] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: TARGET, startBlock: OWN_START, subgraph: ""});
        dataSources[1] = DataSource({target: TARGET, startBlock: NAMED_START, subgraph: NAME});
        return
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources});
    }

    function echoed(DeclaredState memory declared, Observation memory asked, bool success, bytes memory returnData)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(ROOT_SAFE, LibDeclaredState.expectedStateHash(declared), asked.data, success, returnData);
    }

    function testPlanOfOneContractUnderTwoSubgraphsHandsEachRequestTheSetItsOwnDataSourceVouchesFor() external {
        DeclaredState memory declared = underBoth();
        Vm source = LibSubgraphSnapshotFile.write(
            "plan-two-subgraphs-both-sound",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(TARGET, keccak256(request(NAME, false).data), hints()),
            LibSubgraphSnapshotFile.dataSource(TARGET, OWN_START, true),
            LibSubgraphSnapshotFile.subgraph(NAME, LibSubgraphSnapshotFile.dataSource(TARGET, NAMED_START, true))
        );
        DeclaredStatePlan memory planned = this.externalPlan(source, declared);
        assertEq(planned.calls.length, 2);
        assertEq(planned.calls[0].data, echoed(declared, request("", true), true, abi.encode(new bytes32[](0))));
        assertEq(planned.calls[1].data, echoed(declared, request(NAME, false), true, abi.encode(hints())));
    }

    function testPlanOfOneContractUnderTwoSubgraphsRefusesTheNamedRequestOnTheNamedEntryAlone() external {
        DeclaredState memory declared = underBoth();
        Vm source = LibSubgraphSnapshotFile.write(
            "plan-two-subgraphs-named-refused",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(TARGET, keccak256(request("", true).data), hints()),
            LibSubgraphSnapshotFile.dataSource(TARGET, OWN_START, true),
            LibSubgraphSnapshotFile.subgraph(NAME, LibSubgraphSnapshotFile.dataSource(TARGET, NAMED_START, false))
        );
        DeclaredStatePlan memory planned = this.externalPlan(source, declared);
        assertEq(planned.calls.length, 2);
        assertEq(planned.calls[0].data, echoed(declared, request("", true), true, abi.encode(hints())));
        assertEq(
            planned.calls[1].data,
            echoed(
                declared,
                request(NAME, false),
                false,
                abi.encodeWithSelector(LibDeclaredState.DataSourceStartsAfterCreation.selector, TARGET, NAMED_START)
            )
        );
    }

    function testPlanOfOneContractUnderTwoSubgraphsRefusesTheUnnamedRequestOnTheUnnamedEntryAlone() external {
        DeclaredState memory declared = underBoth();
        Vm source = LibSubgraphSnapshotFile.write(
            "plan-two-subgraphs-unnamed-refused",
            INDEXED_BLOCK,
            "",
            LibSubgraphSnapshotFile.set(TARGET, keccak256(request(NAME, false).data), hints()),
            LibSubgraphSnapshotFile.dataSource(TARGET, NAMED_START, true),
            LibSubgraphSnapshotFile.subgraph(NAME, LibSubgraphSnapshotFile.dataSource(TARGET, NAMED_START, true))
        );
        DeclaredStatePlan memory planned = this.externalPlan(source, declared);
        assertEq(planned.calls.length, 2);
        assertEq(
            planned.calls[0].data,
            echoed(
                declared,
                request("", true),
                false,
                abi.encodeWithSelector(
                    LibDeclaredState.DataSourceStartMismatch.selector, TARGET, OWN_START, NAMED_START
                )
            )
        );
        assertEq(planned.calls[1].data, echoed(declared, request(NAME, false), true, abi.encode(hints())));
    }

    function testPlanRefusesTheSameTargetDeclaredTwiceUnderOneSubgraph(
        address target,
        string memory subgraph,
        uint256 firstStart,
        uint256 secondStart
    ) external {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: target, startBlock: firstStart, subgraph: subgraph});
        dataSources[1] = DataSource({target: target, startBlock: secondStart, subgraph: subgraph});
        DeclaredState memory declared = rootSafeAlone(dataSources);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DuplicateDataSource.selector, target));
        this.externalPlan(vm, declared);
    }

    function testPlanRefusesATargetAndSubgraphRepeatedAfterTheSameTargetUnderAnother(
        address target,
        string memory subgraph,
        string memory between
    ) external {
        vm.assume(keccak256(bytes(subgraph)) != keccak256(bytes(between)));
        DataSource[] memory dataSources = new DataSource[](3);
        dataSources[0] = DataSource({target: target, startBlock: 1, subgraph: subgraph});
        dataSources[1] = DataSource({target: target, startBlock: 2, subgraph: between});
        dataSources[2] = DataSource({target: target, startBlock: 3, subgraph: subgraph});
        DeclaredState memory declared = rootSafeAlone(dataSources);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DuplicateDataSource.selector, target));
        this.externalPlan(vm, declared);
    }

    function testPlanAcceptsTheSameTargetUnnamedAndUnderAName(address target, string memory subgraph, bool unnamedFirst)
        external
        view
    {
        vm.assume(bytes(subgraph).length > 0);
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: target, startBlock: 7, subgraph: unnamedFirst ? "" : subgraph});
        dataSources[1] = DataSource({target: target, startBlock: 7, subgraph: unnamedFirst ? subgraph : ""});
        assertEq(this.externalPlan(vm, rootSafeAlone(dataSources)).calls.length, 0);
    }

    function testPlanAcceptsTheSameTargetUnderTwoDifferentNames(
        address target,
        string memory first,
        string memory second
    ) external view {
        vm.assume(keccak256(bytes(first)) != keccak256(bytes(second)));
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: target, startBlock: 7, subgraph: first});
        dataSources[1] = DataSource({target: target, startBlock: 7, subgraph: second});
        assertEq(this.externalPlan(vm, rootSafeAlone(dataSources)).calls.length, 0);
    }
}
