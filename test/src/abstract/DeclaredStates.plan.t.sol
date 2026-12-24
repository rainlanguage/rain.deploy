// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationForm, Resource} from "../../../src/interface/IResourceKind.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";
import {MultiChainDeclaredStates} from "../../concrete/MultiChainDeclaredStates.sol";
import {SecondNamespaceDeclaredStates} from "../../concrete/SecondNamespaceDeclaredStates.sol";

contract DeclaredStatesPlanTest is Test {
    address internal constant ROOT = LibRegistryAuthority.ROOT_AUTHORITY;

    IMigrationRegistryV5 internal sRegistry;
    MockObservationEchoResourceKind internal sEchoKind;
    MockPlannedCallsResourceKind internal sCallsKind;
    MockScriptedAnswer internal sObserved;
    MultiChainDeclaredStates internal sBinding;
    SecondNamespaceDeclaredStates internal sSecondBinding;

    function setUp() public {
        sRegistry = IMigrationRegistryV5(
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"))
        );
        sEchoKind = new MockObservationEchoResourceKind();
        sCallsKind = new MockPlannedCallsResourceKind();
        sObserved = new MockScriptedAnswer();
        sObserved.setAnswer(false, hex"aa");
        sBinding = new MultiChainDeclaredStates(new uint256[](0), new address[](0));
        sSecondBinding = new SecondNamespaceDeclaredStates(new uint256[](0), new address[](0));
    }

    function stateOf(address rootSafe) internal view returns (DeclaredState memory) {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(sObserved), data: hex"01"});
        Resource[] memory resources = new Resource[](2);
        resources[0] = sEchoKind.resource("echo", observations);
        resources[1] = sCallsKind.declaringSafe("root safe", rootSafe);
        return DeclaredState({
            chainId: block.chainid, rootSafe: rootSafe, resources: resources, dataSources: new DataSource[](0)
        });
    }

    /// The second parameter the echo kind's hook was handed.
    function handed(DeclaredStatePlan memory planned) internal pure returns (bytes32) {
        assertEq(planned.calls.length, 1);
        (, bytes32 second,,,) = abi.decode(planned.calls[0].data, (address, bytes32, bytes, bool, bytes));
        return second;
    }

    function land(bytes32 namespace, bytes32 migration) internal {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({writer: ROOT, namespace: namespace, migration: MIGRATION_HEAD_GENESIS});
        vm.prank(ROOT);
        sRegistry.applyMigrationV5(ROOT, namespace, migration, prerequisites, "");
    }

    function assumeLandable(address rootSafe, bytes32 landed) internal pure {
        vm.assume(rootSafe != address(0));
        vm.assume(landed != bytes32(0) && landed != MIGRATION_HEAD_GENESIS);
    }

    function testPlanHandsTheKindTheRecordAtTheHeadOfTheBindingsNamespace(address rootSafe) external view {
        vm.assume(rootSafe != address(0));
        DeclaredState memory state = stateOf(rootSafe);
        bytes32 stateHash = LibDeclaredState.expectedStateHash(state);

        bytes32 second = handed(sBinding.exposedPlan(vm, state));

        assertEq(second, keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
        assertEq(second, LibDeclaredStateBundle.recordAtHead(sBinding.NAMESPACE(), stateHash));
    }

    function testPlanHandsTheNewRecordOnceTheRootLineHeadMoves(address rootSafe, bytes32 landed) external {
        assumeLandable(rootSafe, landed);
        DeclaredState memory state = stateOf(rootSafe);
        bytes32 stateHash = LibDeclaredState.expectedStateHash(state);
        bytes32 before = handed(sBinding.exposedPlan(vm, state));

        land(sBinding.NAMESPACE(), landed);

        bytes32 moved = handed(sBinding.exposedPlan(vm, state));
        assertEq(moved, keccak256(abi.encode(stateHash, landed)));
        assertEq(moved, LibDeclaredStateBundle.recordAtHead(sBinding.NAMESPACE(), stateHash));
        assertNotEq(moved, before);
    }

    function testBindingsWithDifferentNamespacesHandDifferentSaltsForOneState(address rootSafe) external view {
        vm.assume(rootSafe != address(0));
        DeclaredState memory state = stateOf(rootSafe);
        assertNotEq(sBinding.NAMESPACE(), sSecondBinding.SECOND_NAMESPACE());

        assertNotEq(handed(sBinding.exposedPlan(vm, state)), handed(sSecondBinding.exposedPlan(vm, state)));
    }

    function testEachBindingHandsTheRecordAtTheHeadOfItsOwnNamespace(address rootSafe, bytes32 landed) external {
        assumeLandable(rootSafe, landed);
        DeclaredState memory state = stateOf(rootSafe);
        bytes32 stateHash = LibDeclaredState.expectedStateHash(state);

        land(sSecondBinding.SECOND_NAMESPACE(), landed);

        assertEq(handed(sBinding.exposedPlan(vm, state)), keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)));
        assertEq(handed(sSecondBinding.exposedPlan(vm, state)), keccak256(abi.encode(stateHash, landed)));
    }
}
