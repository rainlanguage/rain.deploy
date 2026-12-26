// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {SubgraphSetQuery} from "../../../../src/interface/IResourceKind.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockAccessControl} from "../../../concrete/MockAccessControl.sol";
import {MockAccessControlEnumerable} from "../../../concrete/MockAccessControlEnumerable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract RoleSetResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant STRANGER = address(0xBEEF);
    uint256 internal constant TIMELOCK_DELAY = 1 days;

    uint256 internal constant OBSERVATIONS_BESIDE_MEMBERS = 6;
    uint256 internal constant HOLDERS_FROM_END = 4;
    uint256 internal constant ADMIN_FROM_END = 3;
    uint256 internal constant ADMIN_HOLDERS_FROM_END = 2;
    uint256 internal constant ADMIN_MEMBERS_FROM_END = 1;
    uint256 internal constant ONE_WORD = 32;

    address internal constant A = address(0xA1);
    address internal constant B = address(0xB2);
    address internal constant C = address(0xC3);
    address internal constant D = address(0xD4);
    bytes32 internal constant ROLE = keccak256("MINTER");

    RoleSetResourceKind internal kind;
    MockAccessControl internal target;
    MockAccessControlEnumerable internal enumerable;

    function setUp() public {
        kind = new RoleSetResourceKind();
        target = new MockAccessControl(ROOT_SAFE);
        enumerable = new MockAccessControlEnumerable(ROOT_SAFE);
    }

    function members(address first) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = first;
        return list;
    }

    function members(address first, address second, address third) internal pure returns (address[] memory) {
        address[] memory list = new address[](3);
        list[0] = first;
        list[1] = second;
        list[2] = third;
        return list;
    }

    function declaration(address targetAddress, bytes32 adminRole, address[] memory list)
        internal
        pure
        returns (RoleSetDeclaration memory)
    {
        return RoleSetDeclaration({
            target: targetAddress, roleName: "MINTER", role: ROLE, adminRole: adminRole, members: list
        });
    }

    function declaration(address targetAddress, address[] memory list)
        internal
        view
        returns (RoleSetDeclaration memory)
    {
        return declaration(targetAddress, target.DEFAULT_ADMIN_ROLE(), list);
    }

    function data(address targetAddress, bytes32 adminRole, address[] memory list)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(declaration(targetAddress, adminRole, list));
    }

    function data(address targetAddress, address[] memory list) internal view returns (bytes memory) {
        return abi.encode(declaration(targetAddress, list));
    }

    function grant(address member) internal {
        vm.prank(ROOT_SAFE);
        target.grantRole(ROLE, member);
    }

    function grantEnumerable(address member) internal {
        vm.prank(ROOT_SAFE);
        enumerable.grantRole(ROLE, member);
    }

    function grantAs(address admin, address roleTarget, bytes32 role, address account) internal {
        vm.prank(admin);
        IAccessControl(roleTarget).grantRole(role, account);
    }

    function mockRoleAdmin(address roleTarget, bytes32 adminRole) internal {
        vm.mockCall(roleTarget, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)), abi.encode(adminRole));
    }

    function proposedOnBy(address proposer) internal returns (TimelockController) {
        return new TimelockController(TIMELOCK_DELAY, members(proposer), new address[](0), address(0));
    }

    function applyCalls(PlannedCall[] memory calls) internal {
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(ROOT_SAFE);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
    }

    function assertGrantEdges(
        PlannedCall memory call,
        address authority,
        address targetAddress,
        bytes32 adminRole,
        address member
    ) internal pure {
        assertEq(
            call.uses,
            LibEdge.two(LibEdge.controls(authority, targetAddress, adminRole), LibEdge.initialised(targetAddress))
        );
        assertEq(call.creates, LibEdge.one(LibEdge.controls(member, targetAddress, ROLE)));
        assertEq(call.destroys.length, 0);
    }

    function assertGrantEdges(PlannedCall memory call, address targetAddress, address member) internal pure {
        assertGrantEdges(call, ROOT_SAFE, targetAddress, bytes32(0), member);
    }

    function assertRevokeEdges(
        PlannedCall memory call,
        address authority,
        address targetAddress,
        bytes32 adminRole,
        address holder
    ) internal pure {
        assertEq(
            call.uses,
            LibEdge.two(LibEdge.controls(authority, targetAddress, adminRole), LibEdge.initialised(targetAddress))
        );
        assertEq(call.creates.length, 0);
        assertEq(call.destroys, LibEdge.one(LibEdge.controls(holder, targetAddress, ROLE)));
    }

    function assertRevokeEdges(PlannedCall memory call, address targetAddress, address holder) internal pure {
        assertRevokeEdges(call, ROOT_SAFE, targetAddress, bytes32(0), holder);
    }

    function assertGrantOfAThenRevokeOfC(
        PlannedCall[] memory calls,
        address authority,
        address timelock,
        address targetAddress,
        bytes32 adminRole
    ) internal pure {
        assertEq(calls.length, 2);
        assertEq(calls[0].timelock, timelock);
        assertEq(calls[0].target, targetAddress);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertGrantEdges(calls[0], authority, targetAddress, adminRole, A);
        assertEq(calls[1].timelock, timelock);
        assertEq(calls[1].target, targetAddress);
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertRevokeEdges(calls[1], authority, targetAddress, adminRole, C);
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("token", declaration(address(target), members(A, B, C)));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "token");
        assertEq(resource.data, data(address(target), members(A, B, C)));
    }

    function testNameIsRoleSet() external view {
        assertEq(kind.name(), "role-set");
    }

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory declared = kind.declares(anyData);
        assertEq(declared.safe, address(0));
        assertEq(declared.timelock, address(0));
    }

    function observed(bytes memory declared, bytes32[] memory held) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        results[results.length - HOLDERS_FROM_END].success = true;
        results[results.length - HOLDERS_FROM_END].returnData = abi.encode(held);
        return results;
    }

    function observed(bytes memory declared) internal view returns (ObservationResult[] memory) {
        return observed(declared, new bytes32[](0));
    }

    function observed(bytes memory declared, bytes32[] memory held, bytes32[] memory adminHeld)
        internal
        view
        returns (ObservationResult[] memory)
    {
        ObservationResult[] memory results = observed(declared, held);
        results[results.length - ADMIN_HOLDERS_FROM_END].success = true;
        results[results.length - ADMIN_HOLDERS_FROM_END].returnData = abi.encode(adminHeld);
        return results;
    }

    function hints(address[] memory accounts) internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            list[i] = bytes32(uint256(uint160(accounts[i])));
        }
        return list;
    }

    function hints(address first) internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](1);
        list[0] = bytes32(uint256(uint160(first)));
        return list;
    }

    function hints(address first, address second) internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](2);
        list[0] = bytes32(uint256(uint160(first)));
        list[1] = bytes32(uint256(uint160(second)));
        return list;
    }

    function planObserved(string memory label, bytes memory declared, bytes32[] memory held)
        internal
        view
        returns (PlannedCall[] memory)
    {
        return kind.plan(ROOT_SAFE, STATE_HASH, label, declared, new bytes[](0), observed(declared, held));
    }

    function planObserved(string memory label, bytes memory declared) internal view returns (PlannedCall[] memory) {
        return planObserved(label, declared, new bytes32[](0));
    }

    function holderSetQuery(address roleTarget) internal pure returns (bytes memory) {
        return holderSetQuery(roleTarget, ROLE);
    }

    function holderSetQuery(address roleTarget, bytes32 role) internal pure returns (bytes memory) {
        string[] memory fields = new string[](1);
        fields[0] = "account";
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "",
                collection: "roleGrants",
                filter: string.concat(
                    "contract: \"", Strings.toHexString(roleTarget), "\", role: \"", vm.toString(role), "\""
                ),
                fields: fields,
                onDataSource: true
            })
        );
    }

    function testObserveIsEnumerabilityThenMembersThenHasRolePerMemberThenHolderSetThenRoleAdminThenAdminRoleHolderSetThenAdminRoleMembers()
        external
        view
    {
        Observation[] memory observations = kind.observe(data(address(target), members(C, A, B)));
        address[] memory expected = members(C, A, B);
        assertEq(observations.length, 9);
        for (uint256 i = 0; i < 9; i++) {
            assertEq(observations[i].target, address(target));
            assertEq(
                uint256(observations[i].form),
                uint256(i == 5 || i == 7 ? ObservationForm.SubgraphSet : ObservationForm.StaticCall)
            );
        }
        assertEq(
            observations[0].data,
            abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        assertEq(observations[1].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        for (uint256 i = 0; i < 3; i++) {
            assertEq(observations[i + 2].data, abi.encodeCall(IAccessControl.hasRole, (ROLE, expected[i])));
        }
        assertEq(observations[5].data, holderSetQuery(address(target)));
        assertEq(observations[6].data, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
        assertEq(observations[7].data, holderSetQuery(address(target), bytes32(0)));
        assertEq(observations[8].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (bytes32(0))));
    }

    function testObserveNoMembersIsEnumerabilityMembersHolderSetRoleAdminAdminRoleHolderSetAndAdminRoleMembers()
        external
        view
    {
        Observation[] memory observations = kind.observe(data(address(target), new address[](0)));
        assertEq(observations.length, 6);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[2].form), uint256(ObservationForm.SubgraphSet));
        assertEq(uint256(observations[3].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[4].form), uint256(ObservationForm.SubgraphSet));
        assertEq(uint256(observations[5].form), uint256(ObservationForm.StaticCall));
        assertEq(
            observations[0].data,
            abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        assertEq(observations[1].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        assertEq(observations[2].target, address(target));
        assertEq(observations[2].data, holderSetQuery(address(target)));
        assertEq(observations[3].data, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
        assertEq(observations[4].target, address(target));
        assertEq(observations[4].data, holderSetQuery(address(target), bytes32(0)));
        assertEq(observations[5].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (bytes32(0))));
    }

    function staticCall(address roleTarget, bytes memory callData) internal pure returns (Observation memory) {
        return Observation({form: ObservationForm.StaticCall, target: roleTarget, data: callData});
    }

    function subgraphSet(address roleTarget, bytes32 role) internal pure returns (Observation memory) {
        return
            Observation({form: ObservationForm.SubgraphSet, target: roleTarget, data: holderSetQuery(roleTarget, role)});
    }

    function expectedObservations(address roleTarget, bytes32 adminRole, address[] memory list)
        internal
        pure
        returns (Observation[] memory)
    {
        Observation[] memory expected = new Observation[](list.length + OBSERVATIONS_BESIDE_MEMBERS);
        uint256 cursor = 0;
        expected[cursor++] = staticCall(
            roleTarget, abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        expected[cursor++] = staticCall(roleTarget, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        for (uint256 i = 0; i < list.length; i++) {
            expected[cursor++] = staticCall(roleTarget, abi.encodeCall(IAccessControl.hasRole, (ROLE, list[i])));
        }
        expected[cursor++] = subgraphSet(roleTarget, ROLE);
        expected[cursor++] = staticCall(roleTarget, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
        expected[cursor++] = subgraphSet(roleTarget, adminRole);
        expected[cursor++] = staticCall(roleTarget, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (adminRole)));
        return expected;
    }

    function testObserveTargetWithoutCodeStatesTheFullObservationList(
        address codeless,
        bytes32 adminRole,
        address[] memory list
    ) external view {
        vm.assume(codeless.code.length == 0);
        assertEq(
            abi.encode(kind.observe(data(codeless, adminRole, list))),
            abi.encode(expectedObservations(codeless, adminRole, list))
        );
    }

    function testObserveAdminRoleHolderSetAndMemberReadCarryTheDeclaredAdminRole(bytes32 adminRole) external view {
        Observation[] memory observations = kind.observe(data(address(target), adminRole, members(A)));
        assertEq(
            observations[observations.length - ADMIN_HOLDERS_FROM_END].data, holderSetQuery(address(target), adminRole)
        );
        assertEq(
            observations[observations.length - ADMIN_MEMBERS_FROM_END].data,
            abi.encodeCall(AccessControlEnumerable.getRoleMembers, (adminRole))
        );
    }

    function observedReverting(MockScriptedAnswer scripted, bytes memory declared)
        internal
        returns (ObservationResult[] memory)
    {
        Observation[] memory observations = kind.observe(declared);
        scripted.setAnswer(true, hex"c0ffee");
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), observations);
        results[results.length - HOLDERS_FROM_END].success = true;
        results[results.length - HOLDERS_FROM_END].returnData = abi.encode(new bytes32[](0));
        return results;
    }

    function testPlanRevertingGetRoleAdminRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        bytes memory declared = data(address(reverting), members(A, B, C));
        ObservationResult[] memory results = observedReverting(reverting, declared);
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanAuthorityIsTheRootSafeHoldingTheDeclaredAdminRole(bytes32 adminRole) external {
        MockAccessControl administered = new MockAccessControl(STRANGER);
        mockRoleAdmin(address(administered), adminRole);
        grantAs(STRANGER, address(administered), adminRole, ROOT_SAFE);
        PlannedCall[] memory calls = planObserved("token", data(address(administered), adminRole, members(A)));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertGrantEdges(calls[0], ROOT_SAFE, address(administered), adminRole, A);
    }

    function testPlanRevertingHasRoleRaisesObservationRevertedForFirstMember() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        bytes memory declared = data(address(reverting), members(A, B, C));
        ObservationResult[] memory results = observedReverting(reverting, declared);
        results[results.length - ADMIN_FROM_END].success = true;
        results[results.length - ADMIN_FROM_END].returnData = abi.encode(bytes32(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(IAccessControl.hasRole, (ROLE, A)),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanPresenceObservationRevertedCarriesTheRevertingHasRoleResult(uint256 index) external {
        index = bound(index, 0, 2);
        bytes memory declared = data(address(target), members(A, B, C));
        ObservationResult[] memory results = observed(declared);
        results[index + 2] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: address(0xBAD),
            data: hex"0102",
            success: false,
            returnData: hex"0304"
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, address(0xBAD), hex"0102", hex"0304")
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanAllHeldPlansNoCalls() external {
        grant(A);
        grant(B);
        grant(C);
        assertEq(planObserved("token", data(address(target), members(A, B, C))).length, 0);
    }

    function testPlanNoMembersPlansNoCalls() external view {
        assertEq(planObserved("token", data(address(target), new address[](0))).length, 0);
    }

    function testPlanMissingMembersPlansOneGrantEachInDeclarationOrder() external {
        grant(B);
        PlannedCall[] memory calls = planObserved("token", data(address(target), members(C, B, A)));
        assertEq(calls.length, 2);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[1].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[1].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertEq(calls[0].description, "grant MINTER on token to 0x00000000000000000000000000000000000000c3");
        assertEq(calls[1].description, "grant MINTER on token to 0x00000000000000000000000000000000000000a1");
        assertGrantEdges(calls[0], address(target), C);
        assertGrantEdges(calls[1], address(target), A);
    }

    function testPlanPlainAccessControlRevokesAConfirmedUndeclaredHolder() external {
        grant(C);
        PlannedCall[] memory calls = planObserved("token", data(address(target), new address[](0)), hints(C));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertEq(calls[0].description, "revoke MINTER on token from 0x00000000000000000000000000000000000000c3");
        assertRevokeEdges(calls[0], address(target), C);
    }

    function testPlanPlainAccessControlSkipsAHintNoLongerHoldingTheRole() external {
        grant(C);
        vm.prank(ROOT_SAFE);
        target.revokeRole(ROLE, C);
        assertEq(planObserved("token", data(address(target), new address[](0)), hints(C)).length, 0);
    }

    function testPlanPlainAccessControlSkipsAHintThatNeverHeldTheRole() external view {
        assertEq(planObserved("token", data(address(target), new address[](0)), hints(D)).length, 0);
    }

    function testPlanPlainAccessControlKeepsAHeldDeclaredMemberHint() external {
        grant(A);
        assertEq(planObserved("token", data(address(target), members(A)), hints(A)).length, 0);
    }

    function testPlanPlainAccessControlKeepsAHolderTheSubgraphDoesNotName() external {
        grant(C);
        assertEq(planObserved("token", data(address(target), new address[](0))).length, 0);
    }

    function testPlanPlainAccessControlGrantsMissingThenRevokesConfirmedInHintOrder() external {
        grant(D);
        grant(C);
        PlannedCall[] memory calls = planObserved("token", data(address(target), members(A)), hints(D, C));
        assertEq(calls.length, 3);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertGrantEdges(calls[0], address(target), A);
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, D)));
        assertRevokeEdges(calls[1], address(target), D);
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertRevokeEdges(calls[2], address(target), C);
    }

    function testPlanPlainAccessControlRevokesConvergeToNoCalls() external {
        grant(C);
        grant(D);
        applyCalls(planObserved("token", data(address(target), members(A)), hints(C, D)));
        assertTrue(target.hasRole(ROLE, A));
        assertFalse(target.hasRole(ROLE, C));
        assertFalse(target.hasRole(ROLE, D));
        assertEq(planObserved("token", data(address(target), members(A)), hints(C, D)).length, 0);
    }

    function testPlanPlainAccessControlFailedHolderSetRaisesObservationReverted(bytes memory returnData) external {
        bytes memory declared = data(address(target), members(A));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        results[results.length - HOLDERS_FROM_END].success = false;
        results[results.length - HOLDERS_FROM_END].returnData = returnData;
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, address(target), holderSetQuery(address(target)), returnData
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanEnumerableIgnoresAFailedHolderSet() external {
        grantEnumerable(C);
        bytes memory declared = data(address(enumerable), new address[](0));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        results[results.length - HOLDERS_FROM_END].success = false;
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
    }

    function testPlanEnumerableRevokeOfTheRootSafeDestroysItsRoleEdge() external {
        grantEnumerable(ROOT_SAFE);
        grantEnumerable(C);
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), new address[](0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, ROOT_SAFE)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertRevokeEdges(calls[0], address(enumerable), ROOT_SAFE);
        assertRevokeEdges(calls[1], address(enumerable), C);
    }

    function testPlanEnumerableRevokesUndeclaredHolder() external {
        grantEnumerable(C);
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), new address[](0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(enumerable));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertEq(calls[0].description, "revoke MINTER on token from 0x00000000000000000000000000000000000000c3");
        assertRevokeEdges(calls[0], address(enumerable), C);
    }

    function testPlannedGrantsConvergeToNoCalls() external {
        PlannedCall[] memory calls = planObserved("token", data(address(target), members(A, B, C)));
        assertEq(calls.length, 3);
        applyCalls(calls);
        assertEq(planObserved("token", data(address(target), members(A, B, C))).length, 0);
    }

    function testPlanEnumerableHeldExactlyPlansNoCalls() external {
        grantEnumerable(A);
        grantEnumerable(B);
        assertEq(planObserved("token", data(address(enumerable), members(B, A, C))).length, 1);
        grantEnumerable(C);
        assertEq(planObserved("token", data(address(enumerable), members(B, A, C))).length, 0);
    }

    function testPlanEnumerableEmptyRoleGrantsEveryMemberInDeclarationOrder() external view {
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), members(C, A, B)));
        assertEq(calls.length, 3);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, B)));
    }

    function testPlanEnumerableGrantsMissingThenRevokesUndeclared() external {
        grantEnumerable(A);
        grantEnumerable(B);
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), members(B, C, D)));
        assertEq(calls.length, 3);

        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(enumerable));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[0].description, "grant MINTER on token to 0x00000000000000000000000000000000000000c3");

        assertGrantEdges(calls[0], address(enumerable), C);
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, D)));
        assertGrantEdges(calls[1], address(enumerable), D);

        assertEq(calls[2].timelock, address(0));
        assertEq(calls[2].target, address(enumerable));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, A)));
        assertEq(calls[2].description, "revoke MINTER on token from 0x00000000000000000000000000000000000000a1");
        assertRevokeEdges(calls[2], address(enumerable), A);
    }

    function testPlanEnumerableRevokesInGetRoleMembersOrder() external {
        grantEnumerable(C);
        grantEnumerable(A);
        grantEnumerable(B);
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), members(A)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, B)));
    }

    function testPlanEnumerableEmptyDeclarationRevokesEveryHolder() external {
        grantEnumerable(A);
        grantEnumerable(B);
        PlannedCall[] memory calls = planObserved("token", data(address(enumerable), new address[](0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, A)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, B)));
    }

    function testPlanEnumerableGrantsAndRevokesConvergeToNoCalls() external {
        grantEnumerable(A);
        grantEnumerable(B);
        applyCalls(planObserved("token", data(address(enumerable), members(B, C, D))));
        address[] memory held = enumerable.getRoleMembers(ROLE);
        assertEq(held.length, 3);
        assertTrue(enumerable.hasRole(ROLE, B));
        assertTrue(enumerable.hasRole(ROLE, C));
        assertTrue(enumerable.hasRole(ROLE, D));
        assertFalse(enumerable.hasRole(ROLE, A));
        assertEq(planObserved("token", data(address(enumerable), members(B, C, D))).length, 0);
    }

    function testPlanEnumerableRevertingGetRoleMembersRaisesObservationReverted(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        bytes memory declared = data(address(enumerable), members(A, B, C));
        ObservationResult[] memory results = observed(declared);
        results[1] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanEnumerableIgnoresHasRoleReads() external {
        grantEnumerable(A);
        bytes memory declared = data(address(enumerable), members(A, B, C));
        ObservationResult[] memory results = observed(declared);
        for (uint256 i = 2; i < results.length - ADMIN_FROM_END; i++) {
            results[i] = ObservationResult({
                form: ObservationForm.StaticCall, target: address(0xBAD), data: "", success: false, returnData: ""
            });
        }
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, B)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
    }

    function testPlanAnyNonZeroEnumerabilityWordIsEnumerable(uint256 word, bytes memory tail) external {
        vm.assume(word != 0);
        grantEnumerable(C);
        bytes memory declared = data(address(enumerable), new address[](0));
        ObservationResult[] memory results = observed(declared);
        results[0].returnData = abi.encodePacked(word, tail);
        assertEq(kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results).length, 1);
    }

    function assertPresenceOnlyWhenEnumerabilityIs(bool success, bytes memory returnData) internal {
        grantEnumerable(C);
        bytes memory declared = data(address(enumerable), members(A));
        ObservationResult[] memory results = observed(declared);
        results[0].success = success;
        results[0].returnData = returnData;
        results[1] = ObservationResult({
            form: ObservationForm.StaticCall, target: address(0xBAD), data: "", success: false, returnData: ""
        });
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
    }

    function testPlanRevertingSupportsInterfaceIsPresenceOnly(bytes memory returnData) external {
        assertPresenceOnlyWhenEnumerabilityIs(false, returnData);
    }

    function testPlanFalseSupportsInterfaceIsPresenceOnly() external {
        assertPresenceOnlyWhenEnumerabilityIs(true, abi.encode(false));
    }

    function testPlanShortSupportsInterfaceReturnIsPresenceOnly(bytes memory returnData) external {
        vm.assume(returnData.length < 32);
        assertPresenceOnlyWhenEnumerabilityIs(true, returnData);
    }

    function testPlanTargetAnsweringFalseToEveryReadButTheRootSafesAdminRoleIsPresenceOnly() external {
        MockScriptedAnswer answersFalse = new MockScriptedAnswer();
        answersFalse.setAnswer(false, abi.encode(false));
        vm.mockCall(
            address(answersFalse),
            abi.encodeCall(IAccessControl.hasRole, (target.DEFAULT_ADMIN_ROLE(), ROOT_SAFE)),
            abi.encode(true)
        );
        assertEq(planObserved("token", data(address(answersFalse), new address[](0))).length, 0);
        PlannedCall[] memory calls = planObserved("token", data(address(answersFalse), members(A)));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertGrantEdges(calls[0], address(answersFalse), A);
    }

    function testPlanGrantOnATargetAnsweringFalseToEveryReadIsOutOfReachWhoeverTheAdminHolderSetNames() external {
        MockScriptedAnswer answersFalse = new MockScriptedAnswer();
        answersFalse.setAnswer(false, abi.encode(false));
        bytes32 adminRole = target.DEFAULT_ADMIN_ROLE();
        bytes32[] memory named = hints(ROOT_SAFE, address(proposedOnBy(ROOT_SAFE)));
        bytes memory empty = data(address(answersFalse), new address[](0));
        assertEq(
            kind.plan(ROOT_SAFE, STATE_HASH, "token", empty, new bytes[](0), observed(empty, new bytes32[](0), named))
            .length,
            0
        );
        bytes memory declared = data(address(answersFalse), members(A));
        ObservationResult[] memory results = observed(declared, new bytes32[](0), named);
        vm.expectRevert(
            abi.encodeWithSelector(RoleSetResourceKind.AdminRoleOutOfReach.selector, address(answersFalse), adminRole)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanGrantOnATargetAnsweringFalseToEveryReadRaisesObservationRevertedForAFailedAdminHolderSet(bytes memory returnData)
        external
    {
        MockScriptedAnswer answersFalse = new MockScriptedAnswer();
        answersFalse.setAnswer(false, abi.encode(false));
        bytes32 adminRole = target.DEFAULT_ADMIN_ROLE();
        bytes memory declared = data(address(answersFalse), members(A));
        ObservationResult[] memory results = observed(declared);
        results[results.length - ADMIN_HOLDERS_FROM_END].success = false;
        results[results.length - ADMIN_HOLDERS_FROM_END].returnData = returnData;
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(answersFalse),
                holderSetQuery(address(answersFalse), adminRole),
                returnData
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanPlainAccessControlReportsNotEnumerable() external view {
        Observation[] memory observations = kind.observe(data(address(target), new address[](0)));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), observations);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(false));
        assertFalse(results[1].success);
    }

    function administerBy(address roleTarget, bytes32 adminRole, address[] memory holders) internal {
        mockRoleAdmin(roleTarget, adminRole);
        for (uint256 i = 0; i < holders.length; i++) {
            grantAs(STRANGER, roleTarget, adminRole, holders[i]);
        }
        grantAs(STRANGER, roleTarget, ROLE, C);
    }

    function assertAdminRoleMismatch(
        address roleTarget,
        bytes32 declaredAdminRole,
        bytes32 actualAdminRole,
        bytes32[] memory held
    ) internal {
        bytes memory declared = data(roleTarget, declaredAdminRole, members(A));
        ObservationResult[] memory results = observed(declared, held);
        vm.expectRevert(
            abi.encodeWithSelector(
                RoleSetResourceKind.AdminRoleMismatch.selector, roleTarget, ROLE, declaredAdminRole, actualAdminRole
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function assertAdminRoleOutOfReach(address roleTarget, bytes32 adminRole, ObservationResult[] memory results)
        internal
    {
        bytes memory declared = data(roleTarget, adminRole, members(A));
        vm.expectRevert(abi.encodeWithSelector(RoleSetResourceKind.AdminRoleOutOfReach.selector, roleTarget, adminRole));
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanDeclaredAdminRoleDifferingFromTheChainsRefusesAPendingGrant(
        bytes32 declaredAdminRole,
        bytes32 actualAdminRole,
        bool onEnumerable
    ) external {
        vm.assume(declaredAdminRole != actualAdminRole);
        vm.assume(declaredAdminRole != ROLE && actualAdminRole != ROLE);
        address roleTarget = onEnumerable ? address(enumerable) : address(target);
        mockRoleAdmin(roleTarget, actualAdminRole);
        grantAs(ROOT_SAFE, roleTarget, declaredAdminRole, ROOT_SAFE);
        grantAs(ROOT_SAFE, roleTarget, actualAdminRole, ROOT_SAFE);
        assertEq(planObserved("token", data(roleTarget, actualAdminRole, members(A))).length, 1);
        assertAdminRoleMismatch(roleTarget, declaredAdminRole, actualAdminRole, new bytes32[](0));
    }

    function testPlanDeclaredAdminRoleDifferingFromTheChainsRefusesARoleSetAlreadyHeld(
        bytes32 declaredAdminRole,
        bytes32 actualAdminRole,
        bool onEnumerable
    ) external {
        vm.assume(declaredAdminRole != actualAdminRole);
        address roleTarget = onEnumerable ? address(enumerable) : address(target);
        mockRoleAdmin(roleTarget, actualAdminRole);
        grantAs(ROOT_SAFE, roleTarget, ROLE, A);
        assertEq(planObserved("token", data(roleTarget, actualAdminRole, members(A)), hints(A)).length, 0);
        assertAdminRoleMismatch(roleTarget, declaredAdminRole, actualAdminRole, hints(A));
    }

    function testPlanFailedGetRoleAdminRaisesObservationRevertedForARoleSetAlreadyHeld(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        grant(A);
        bytes memory declared = data(address(target), members(A));
        ObservationResult[] memory results = observed(declared, hints(A));
        results[results.length - ADMIN_FROM_END] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function assertAnsweredGetRoleAdminRaisesObservationReverted(
        bytes memory declared,
        ObservationResult[] memory results,
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) internal {
        results[results.length - ADMIN_FROM_END] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: true,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanGetRoleAdminAnswerNotOneWordRaisesObservationRevertedForAPendingGrant(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData,
        bool onEnumerable
    ) external {
        vm.assume(returnData.length != ONE_WORD);
        address roleTarget = onEnumerable ? address(enumerable) : address(target);
        bytes memory declared = data(roleTarget, members(A));
        ObservationResult[] memory results = observed(declared);
        assertEq(kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results).length, 1);
        assertAnsweredGetRoleAdminRaisesObservationReverted(declared, results, resultTarget, resultData, returnData);
    }

    function testPlanGetRoleAdminAnswerNotOneWordRaisesObservationRevertedForARoleSetAlreadyHeld(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData,
        bool onEnumerable
    ) external {
        vm.assume(returnData.length != ONE_WORD);
        address roleTarget = onEnumerable ? address(enumerable) : address(target);
        grantAs(ROOT_SAFE, roleTarget, ROLE, A);
        bytes memory declared = data(roleTarget, members(A));
        ObservationResult[] memory results = observed(declared, hints(A));
        assertEq(kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results).length, 0);
        assertAnsweredGetRoleAdminRaisesObservationReverted(declared, results, resultTarget, resultData, returnData);
    }

    function testPlanTargetWithoutCodeRaisesObservationRevertedForItsEmptyGetRoleAdminAnswer(
        address codeless,
        bytes32 adminRole,
        address[] memory list
    ) external {
        assumeNotPrecompile(codeless);
        assumeNotForgeAddress(codeless);
        vm.assume(codeless.code.length == 0);
        bytes memory declared = data(codeless, adminRole, list);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        assertTrue(results[results.length - ADMIN_FROM_END].success);
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                codeless,
                abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)),
                ""
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), results);
    }

    function testPlanPlainAccessControlPlansThroughTheFirstAdminRoleHolderTheRootSafeProposesOn(bytes32 adminRole)
        external
    {
        address timelock = address(proposedOnBy(ROOT_SAFE));
        address[] memory holders = members(STRANGER, timelock, address(proposedOnBy(ROOT_SAFE)));
        MockAccessControl administered = new MockAccessControl(STRANGER);
        administerBy(address(administered), adminRole, holders);
        bytes memory declared = data(address(administered), adminRole, members(A));
        PlannedCall[] memory calls = kind.plan(
            ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), observed(declared, hints(C), hints(holders))
        );
        assertGrantOfAThenRevokeOfC(calls, timelock, timelock, address(administered), adminRole);
    }

    function testPlanEnumerablePlansThroughTheFirstAdminRoleHolderTheRootSafeProposesOn(bytes32 adminRole) external {
        vm.assume(adminRole != ROLE);
        address timelock = address(proposedOnBy(ROOT_SAFE));
        MockAccessControlEnumerable administered = new MockAccessControlEnumerable(STRANGER);
        administerBy(address(administered), adminRole, members(STRANGER, timelock, address(proposedOnBy(ROOT_SAFE))));
        PlannedCall[] memory calls = planObserved("token", data(address(administered), adminRole, members(A)));
        assertGrantOfAThenRevokeOfC(calls, timelock, timelock, address(administered), adminRole);
    }

    function testPlanRootSafeHoldingTheAdminRoleIsTheAuthorityAheadOfATimelockHolder(
        bytes32 adminRole,
        bool onEnumerable
    ) external {
        vm.assume(adminRole != ROLE);
        address[] memory holders = members(address(proposedOnBy(ROOT_SAFE)), ROOT_SAFE, STRANGER);
        address administered = onEnumerable
            ? address(new MockAccessControlEnumerable(STRANGER))
            : address(new MockAccessControl(STRANGER));
        administerBy(administered, adminRole, holders);
        bytes memory declared = data(administered, adminRole, members(A));
        PlannedCall[] memory calls = kind.plan(
            ROOT_SAFE, STATE_HASH, "token", declared, new bytes[](0), observed(declared, hints(C), hints(holders))
        );
        assertGrantOfAThenRevokeOfC(calls, ROOT_SAFE, address(0), administered, adminRole);
    }

    function testPlanPlainAccessControlAdminRoleHeldOnlyByHoldersTheRootSafeDoesNotReachIsOutOfReach(bytes32 adminRole)
        external
    {
        address[] memory holders = members(STRANGER, address(proposedOnBy(STRANGER)), address(this));
        MockAccessControl administered = new MockAccessControl(STRANGER);
        administerBy(address(administered), adminRole, holders);
        assertAdminRoleOutOfReach(
            address(administered),
            adminRole,
            observed(data(address(administered), adminRole, members(A)), hints(C), hints(holders))
        );
    }

    function testPlanEnumerableAdminRoleHeldOnlyByHoldersTheRootSafeDoesNotReachIsOutOfReach(bytes32 adminRole)
        external
    {
        MockAccessControlEnumerable administered = new MockAccessControlEnumerable(STRANGER);
        administerBy(
            address(administered), adminRole, members(STRANGER, address(proposedOnBy(STRANGER)), address(this))
        );
        assertAdminRoleOutOfReach(
            address(administered), adminRole, observed(data(address(administered), adminRole, members(A)))
        );
    }

    function testPlanPlainAccessControlAdminRoleHintsNotHoldingItOnChainAreOutOfReach(bytes32 adminRole) external {
        MockAccessControl administered = new MockAccessControl(STRANGER);
        mockRoleAdmin(address(administered), adminRole);
        assertAdminRoleOutOfReach(
            address(administered),
            adminRole,
            observed(
                data(address(administered), adminRole, members(A)),
                new bytes32[](0),
                hints(ROOT_SAFE, address(proposedOnBy(ROOT_SAFE)))
            )
        );
    }

    function testDescribeListsRoleAndMembers() external view {
        assertEq(
            kind.describe("token", data(address(target), members(A, B, C))),
            "MINTER on token held by [0x00000000000000000000000000000000000000a1, "
            "0x00000000000000000000000000000000000000b2, 0x00000000000000000000000000000000000000c3]"
        );
    }

    function testDescribeNoMembersIsEmptyList() external view {
        assertEq(kind.describe("token", data(address(target), new address[](0))), "MINTER on token held by []");
    }

    function testEmitJsonEscapesRoleNameAndChecksumsAddresses() external view {
        bytes memory declared = abi.encode(
            RoleSetDeclaration({
                target: address(target),
                roleName: "a\"b",
                role: ROLE,
                adminRole: target.DEFAULT_ADMIN_ROLE(),
                members: members(A, B, C)
            })
        );
        assertEq(
            kind.emitJson(declared),
            string.concat(
                "\"target\":\"",
                vm.toString(address(target)),
                "\",\"role\":\"a\\\"b\",\"roleHash\":\"",
                vm.toString(ROLE),
                "\",\"adminRoleHash\":\"",
                vm.toString(target.DEFAULT_ADMIN_ROLE()),
                "\",\"members\":[\"",
                vm.toString(A),
                "\",\"",
                vm.toString(B),
                "\",\"",
                vm.toString(C),
                "\"]"
            )
        );
    }

    function testEmitJsonEmptyMembersIsEmptyArray() external view {
        assertEq(
            kind.emitJson(data(address(target), new address[](0))),
            string.concat(
                "\"target\":\"",
                vm.toString(address(target)),
                "\",\"role\":\"MINTER\",\"roleHash\":\"",
                vm.toString(ROLE),
                "\",\"adminRoleHash\":\"",
                vm.toString(target.DEFAULT_ADMIN_ROLE()),
                "\",\"members\":[]"
            )
        );
    }

    function testEmitJsonEmitsTheDeclaredAdminRole(bytes32 adminRole) external view {
        assertEq(
            kind.emitJson(data(address(target), adminRole, members(A))),
            string.concat(
                "\"target\":\"",
                vm.toString(address(target)),
                "\",\"role\":\"MINTER\",\"roleHash\":\"",
                vm.toString(ROLE),
                "\",\"adminRoleHash\":\"",
                vm.toString(adminRole),
                "\",\"members\":[\"",
                vm.toString(A),
                "\"]"
            )
        );
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0), members(A, B, C))), "zero target");
    }

    function testCheckRefusesAdjacentDuplicateMember() external view {
        assertEq(kind.check(data(address(target), members(A, A, C))), "duplicate member");
    }

    function testCheckRefusesNonAdjacentDuplicateMember() external view {
        assertEq(kind.check(data(address(target), members(A, B, A))), "duplicate member");
    }

    function testCheckRefusesZeroTargetBeforeDuplicateMember() external view {
        assertEq(kind.check(data(address(0), members(A, A, A))), "zero target");
    }

    function testCheckAcceptsDistinctMembers() external view {
        assertEq(kind.check(data(address(target), members(A, B, C))), "");
    }

    function testCheckAcceptsNoMembers() external view {
        assertEq(kind.check(data(address(target), new address[](0))), "");
    }
}
