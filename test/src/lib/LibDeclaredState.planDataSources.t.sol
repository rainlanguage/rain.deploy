// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    PlannedCall,
    Resource
} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockAccessControl} from "../../concrete/MockAccessControl.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStatePlanDataSourcesTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant HOLDER = address(0xC3);
    bytes32 internal constant ROLE = keccak256("MINTER");
    uint256 internal constant INDEXED_BLOCK = 100;
    uint256 internal constant START_BLOCK = 50;

    RoleSetResourceKind internal kind;
    MockAccessControl internal token;
    MockPlannedCallsResourceKind internal safeKind;

    function setUp() public {
        kind = new RoleSetResourceKind();
        safeKind = new MockPlannedCallsResourceKind();
        token = new MockAccessControl(ROOT_SAFE);
        vm.prank(ROOT_SAFE);
        token.grantRole(ROLE, HOLDER);
    }

    function externalPlanWith(Vm source, DeclaredState memory declared)
        external
        view
        returns (DeclaredStatePlan memory)
    {
        return LibDeclaredState.plan(source, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function sources(address target, uint256 startBlock) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: target, startBlock: startBlock, subgraph: ""});
        return dataSources;
    }

    function rootSafeAlone(DataSource[] memory dataSources) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        return
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources});
    }

    /// The token's role declared empty, so the only call a plan can hold is the revoke of the hinted holder.
    function emptyRole(DataSource[] memory dataSources) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = kind.resource(
            "token",
            RoleSetDeclaration({
                target: address(token),
                roleName: "MINTER",
                role: ROLE,
                adminRole: token.DEFAULT_ADMIN_ROLE(),
                members: new address[](0)
            })
        );
        resources[1] = safeKind.declaringSafe("root safe", ROOT_SAFE);
        return
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources});
    }

    /// The set request the kind states for the token's role.
    function holderSetRequest() internal view returns (bytes memory) {
        Observation[] memory observations = kind.observe(emptyRole(new DataSource[](0)).resources[0].data);
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) return observations[i].data;
        }
        revert("no set");
    }

    /// The role's holder set alone: the root Safe holds the admin role, so that role's holder set is never read.
    function snapshot(string memory name, bool tokenIndexed, string memory dataSources) internal returns (Vm) {
        bytes32[] memory holders = new bytes32[](1);
        holders[0] = bytes32(uint256(uint160(HOLDER)));
        return LibSubgraphSnapshotFile.write(
            string.concat("plan-data-sources-", name),
            INDEXED_BLOCK,
            tokenIndexed ? LibSubgraphSnapshotFile.indexedTarget(address(token)) : "",
            LibSubgraphSnapshotFile.set(address(token), keccak256(holderSetRequest()), holders),
            dataSources
        );
    }

    function assertRevokesTheHintedHolder(Vm source, DeclaredState memory declared) internal view {
        PlannedCall[] memory planned = this.externalPlanWith(source, declared).calls;
        assertEq(planned.length, 1);
        assertEq(planned[0].target, address(token));
        assertEq(planned[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, HOLDER)));
    }

    function assertHolderSetRefused(Vm source, bytes memory refusal) internal {
        DeclaredState memory declared = emptyRole(sources(address(token), START_BLOCK));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, address(token), holderSetRequest(), refusal
            )
        );
        this.externalPlanWith(source, declared);
    }

    function testPlanRefusesARepeatedDataSourceTargetWhateverTheStartBlocks(
        address target,
        uint256 firstStart,
        uint256 secondStart
    ) external {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: target, startBlock: firstStart, subgraph: ""});
        dataSources[1] = DataSource({target: target, startBlock: secondStart, subgraph: ""});
        DeclaredState memory declared = rootSafeAlone(dataSources);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DuplicateDataSource.selector, target));
        this.externalPlanWith(vm, declared);
    }

    function testPlanRefusesADataSourceTargetRepeatedAfterAnother(address target, address between) external {
        vm.assume(target != between);
        DataSource[] memory dataSources = new DataSource[](3);
        dataSources[0] = DataSource({target: target, startBlock: 1, subgraph: ""});
        dataSources[1] = DataSource({target: between, startBlock: 2, subgraph: ""});
        dataSources[2] = DataSource({target: target, startBlock: 3, subgraph: ""});
        DeclaredState memory declared = rootSafeAlone(dataSources);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DuplicateDataSource.selector, target));
        this.externalPlanWith(vm, declared);
    }

    function testPlanAcceptsDistinctDataSourceTargetsSharingAStartBlock(
        address first,
        address second,
        uint256 startBlock
    ) external view {
        vm.assume(first != second);
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: first, startBlock: startBlock, subgraph: ""});
        dataSources[1] = DataSource({target: second, startBlock: startBlock, subgraph: ""});
        assertEq(this.externalPlanWith(vm, rootSafeAlone(dataSources)).calls.length, 0);
    }

    function testPlanRoleSetWithASnapshotTakenForTheDeclaredStartBlockPlansFromTheHints() external {
        assertRevokesTheHintedHolder(
            snapshot("declared-start", true, LibSubgraphSnapshotFile.dataSource(address(token), START_BLOCK, true)),
            emptyRole(sources(address(token), START_BLOCK))
        );
    }

    function testPlanRoleSetOnAnUndeclaredTargetPlansFromTheHintsWithoutADataSourceEntry() external {
        assertRevokesTheHintedHolder(snapshot("undeclared", true, ""), emptyRole(new DataSource[](0)));
    }

    function testPlanRoleSetOnADataSourceMissingFromTheSnapshotRefusesAsNotInSnapshot() external {
        assertHolderSetRefused(
            snapshot("not-in-snapshot", true, ""),
            abi.encodeWithSelector(LibDeclaredState.DataSourceNotInSnapshot.selector, address(token))
        );
    }

    function testPlanRoleSetWithASnapshotTakenForAnotherStartBlockRefusesAsStartMismatch() external {
        assertHolderSetRefused(
            snapshot("start-mismatch", true, LibSubgraphSnapshotFile.dataSource(address(token), START_BLOCK + 1, true)),
            abi.encodeWithSelector(
                LibDeclaredState.DataSourceStartMismatch.selector, address(token), START_BLOCK, START_BLOCK + 1
            )
        );
    }

    function testPlanRoleSetOnADataSourceWithCodeAtItsStartRefusesAsStartsAfterCreation() external {
        assertHolderSetRefused(
            snapshot(
                "starts-after-creation", true, LibSubgraphSnapshotFile.dataSource(address(token), START_BLOCK, false)
            ),
            abi.encodeWithSelector(LibDeclaredState.DataSourceStartsAfterCreation.selector, address(token), START_BLOCK)
        );
    }

    function testPlanRoleSetWithASnapshotTakenForTheDeclaredStartBlockButNotIndexedPlansFromTheHints() external {
        assertRevokesTheHintedHolder(
            snapshot("not-indexed", false, LibSubgraphSnapshotFile.dataSource(address(token), START_BLOCK, true)),
            emptyRole(sources(address(token), START_BLOCK))
        );
    }
}
