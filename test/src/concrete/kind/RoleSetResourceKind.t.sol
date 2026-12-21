// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SafetyRule
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibSafetyRuleBuild} from "../../../lib/LibSafetyRuleBuild.sol";
import {MockSafe} from "../../../concrete/MockSafe.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockAccessControl} from "../../../concrete/MockAccessControl.sol";
import {MockAccessControlEnumerable} from "../../../concrete/MockAccessControlEnumerable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";
import {MockObservationEchoResourceKind} from "../../../concrete/MockObservationEchoResourceKind.sol";

contract RoleSetResourceKindTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant ADMIN = address(0xAD);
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
        target = new MockAccessControl(ADMIN);
        enumerable = new MockAccessControlEnumerable(ADMIN);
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

    function declaration(address targetAddress, address[] memory list)
        internal
        pure
        returns (RoleSetDeclaration memory)
    {
        return RoleSetDeclaration({target: targetAddress, roleName: "MINTER", role: ROLE, members: list});
    }

    function data(address targetAddress, address[] memory list) internal pure returns (bytes memory) {
        return abi.encode(declaration(targetAddress, list));
    }

    function grant(address member) internal {
        vm.prank(ADMIN);
        target.grantRole(ROLE, member);
    }

    function grantEnumerable(address member) internal {
        vm.prank(ADMIN);
        enumerable.grantRole(ROLE, member);
    }

    function applyCalls(PlannedCall[] memory calls) internal {
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(ADMIN);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
    }

    function assertGrantEdges(PlannedCall memory call, address targetAddress, address member) internal pure {
        assertEq(
            call.uses,
            LibEdge.two(LibEdge.controls(ROOT_SAFE, targetAddress, bytes32(0)), LibEdge.initialised(targetAddress))
        );
        assertEq(call.creates, LibEdge.one(LibEdge.controls(member, targetAddress, ROLE)));
        assertEq(call.destroys.length, 0);
    }

    function assertRevokeEdges(PlannedCall memory call, address targetAddress, address holder) internal pure {
        assertEq(
            call.uses,
            LibEdge.two(LibEdge.controls(ROOT_SAFE, targetAddress, bytes32(0)), LibEdge.initialised(targetAddress))
        );
        assertEq(call.creates.length, 0);
        assertEq(call.destroys, LibEdge.one(LibEdge.controls(holder, targetAddress, ROLE)));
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

    function planObserved(string memory label, bytes memory declared) internal view returns (PlannedCall[] memory) {
        return kind.plan(ROOT_SAFE, label, declared, LibDeclaredState.observe(vm, kind.observe(declared)));
    }

    function testObserveIsEnumerabilityThenMembersThenOneHasRolePerMemberInDeclarationOrder() external view {
        Observation[] memory observations = kind.observe(data(address(target), members(C, A, B)));
        address[] memory expected = members(C, A, B);
        assertEq(observations.length, 6);
        for (uint256 i = 0; i < 6; i++) {
            assertEq(observations[i].target, address(target));
            assertEq(uint256(observations[i].form), uint256(ObservationForm.StaticCall));
        }
        assertEq(
            observations[0].data,
            abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        assertEq(observations[1].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        for (uint256 i = 0; i < 3; i++) {
            assertEq(observations[i + 2].data, abi.encodeCall(IAccessControl.hasRole, (ROLE, expected[i])));
        }
        assertEq(observations[5].data, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
    }

    function testObserveNoMembersIsEnumerabilityMembersAndRoleAdminReadsOnly() external view {
        Observation[] memory observations = kind.observe(data(address(target), new address[](0)));
        assertEq(observations.length, 3);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.StaticCall));
        assertEq(uint256(observations[2].form), uint256(ObservationForm.StaticCall));
        assertEq(
            observations[0].data,
            abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        assertEq(observations[1].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        assertEq(observations[2].data, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
    }

    function testPlanRevertingGetRoleAdminRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declared = data(address(reverting), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, "token", declared, results);
    }

    function testPlanAuthorityIsTheRootSafeHoldingTheObservedRoleAdmin(bytes32 adminRole) external view {
        bytes memory declared = data(address(target), members(A));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        results[results.length - 1].returnData = abi.encode(adminRole);
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, "token", declared, results);
        assertEq(calls.length, 1);
        assertEq(
            calls[0].uses,
            LibEdge.two(LibEdge.controls(ROOT_SAFE, address(target), adminRole), LibEdge.initialised(address(target)))
        );
    }

    function testPlanRevertingHasRoleRaisesObservationRevertedForFirstMember() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declared = data(address(reverting), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        results[results.length - 1].success = true;
        results[results.length - 1].returnData = abi.encode(bytes32(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(IAccessControl.hasRole, (ROLE, A)),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, "token", declared, results);
    }

    function testPlanPresenceObservationRevertedCarriesTheRevertingHasRoleResult(uint256 index) external {
        index = bound(index, 0, 2);
        bytes memory declared = data(address(target), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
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
        kind.plan(ROOT_SAFE, "token", declared, results);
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

    function testPlanPlainAccessControlKeepsUndeclaredHolder() external {
        grant(C);
        assertEq(planObserved("token", data(address(target), new address[](0))).length, 0);
        assertEq(planObserved("token", data(address(target), members(A))).length, 1);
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
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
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
        kind.plan(ROOT_SAFE, "token", declared, results);
    }

    function testPlanEnumerableIgnoresHasRoleReads() external {
        grantEnumerable(A);
        bytes memory declared = data(address(enumerable), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        for (uint256 i = 2; i < results.length - 1; i++) {
            results[i] = ObservationResult({
                form: ObservationForm.StaticCall, target: address(0xBAD), data: "", success: false, returnData: ""
            });
        }
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, "token", declared, results);
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, B)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
    }

    function testPlanAnyNonZeroEnumerabilityWordIsEnumerable(uint256 word, bytes memory tail) external {
        vm.assume(word != 0);
        grantEnumerable(C);
        bytes memory declared = data(address(enumerable), new address[](0));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        results[0].returnData = abi.encodePacked(word, tail);
        assertEq(kind.plan(ROOT_SAFE, "token", declared, results).length, 1);
    }

    function assertPresenceOnlyWhenEnumerabilityIs(bool success, bytes memory returnData) internal {
        grantEnumerable(C);
        bytes memory declared = data(address(enumerable), members(A));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declared));
        results[0].success = success;
        results[0].returnData = returnData;
        results[1] = ObservationResult({
            form: ObservationForm.StaticCall, target: address(0xBAD), data: "", success: false, returnData: ""
        });
        PlannedCall[] memory calls = kind.plan(ROOT_SAFE, "token", declared, results);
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

    function testPlanTargetAnsweringFalseToEveryReadIsPresenceOnly() external {
        MockScriptedAnswer answersFalse = new MockScriptedAnswer();
        answersFalse.setAnswer(false, abi.encode(false));
        assertEq(planObserved("token", data(address(answersFalse), new address[](0))).length, 0);
        PlannedCall[] memory calls = planObserved("token", data(address(answersFalse), members(A)));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
    }

    function testPlanPlainAccessControlReportsNotEnumerable() external view {
        Observation[] memory observations = kind.observe(data(address(target), new address[](0)));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, observations);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(false));
        assertFalse(results[1].success);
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
            RoleSetDeclaration({target: address(target), roleName: "a\"b", role: ROLE, members: members(A, B, C)})
        );
        assertEq(
            kind.emitJson(declared),
            string.concat(
                "\"target\":\"",
                vm.toString(address(target)),
                "\",\"role\":\"a\\\"b\",\"roleHash\":\"",
                vm.toString(ROLE),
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
                "\",\"members\":[]"
            )
        );
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(0), members(A, B, C))), "zero target");
    }

    function testCheckRefusesAdjacentDuplicateMember() external view {
        assertEq(
            kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), members(A, A, C))),
            "duplicate member"
        );
    }

    function testCheckRefusesNonAdjacentDuplicateMember() external view {
        assertEq(
            kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), members(A, B, A))),
            "duplicate member"
        );
    }

    function testCheckRefusesZeroTargetBeforeDuplicateMember() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(0), members(A, A, A))), "zero target");
    }

    function testCheckAcceptsDistinctMembers() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), members(A, B, C))), "");
    }

    function testCheckAcceptsNoMembers() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(target), new address[](0))), "");
    }

    function testCheckRefusesDeployKeyAmongMembersUnderNoDeployKey() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(C)),
                new Resource[](0),
                data(address(target), members(A, B, C))
            ),
            "deploy key holds authority"
        );
    }

    function testCheckAcceptsMembersWithoutDeployKeyUnderNoDeployKey() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.noDeployKey(D)),
                new Resource[](0),
                data(address(target), members(A, B, C))
            ),
            ""
        );
    }

    function adminData(address[] memory list) internal view returns (bytes memory) {
        return abi.encode(
            RoleSetDeclaration({target: address(target), roleName: "DEFAULT_ADMIN", role: bytes32(0), members: list})
        );
    }

    function testCheckRefusesAnyNonSafeAdminUnderAuthorityIsSafe() external {
        address safe = address(new MockSafe(MockSafe.Mode.Gate, new address[](0), 1, ""));
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        assertEq(
            kind.check(rules, new Resource[](0), adminData(members(safe, A, address(enumerable)))),
            "authority is not a Safe"
        );
        assertEq(
            kind.check(rules, new Resource[](0), adminData(members(safe, address(target), address(enumerable)))),
            "authority is not a Safe"
        );
    }

    function testCheckAcceptsSafeAdminsUnderAuthorityIsSafe() external {
        address safe = address(new MockSafe(MockSafe.Mode.Gate, new address[](0), 1, ""));
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe()),
                new Resource[](0),
                adminData(members(safe))
            ),
            ""
        );
    }

    function testCheckAcceptsNonSafeMembersOfNonAdminRoleUnderAuthorityIsSafe() external view {
        assertEq(
            kind.check(
                LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe()),
                new Resource[](0),
                data(address(target), members(A, address(target), address(enumerable)))
            ),
            ""
        );
    }

    bytes32 internal constant CERTIFY = keccak256("CERTIFY");
    bytes32 internal constant CERTIFY_ADMIN = keccak256("CERTIFY_ADMIN");

    function roleData(address targetAddress, bytes32 role, address[] memory list) internal pure returns (bytes memory) {
        return abi.encode(RoleSetDeclaration({target: targetAddress, roleName: "R", role: role, members: list}));
    }

    function roleSetPair(bytes memory first, bytes memory second) internal view returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = Resource({kind: kind, label: "first", data: first});
        resources[1] = Resource({kind: kind, label: "second", data: second});
        return resources;
    }

    function testCheckRefusesNonSafeMembersOfSelfAdministeredRoleUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY_ADMIN, CERTIFY_ADMIN);
        address safe = address(new MockSafe(MockSafe.Mode.Gate, new address[](0), 1, ""));
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        assertEq(
            kind.check(
                rules,
                new Resource[](0),
                roleData(address(target), CERTIFY_ADMIN, members(safe, A, address(enumerable)))
            ),
            "authority is not a Safe"
        );
        assertEq(kind.check(rules, new Resource[](0), roleData(address(target), CERTIFY_ADMIN, members(safe))), "");
    }

    function testCheckRefusesNonSafeMembersOfRoleAdministeringADeclaredRoleUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY, CERTIFY_ADMIN);
        address safe = address(new MockSafe(MockSafe.Mode.Gate, new address[](0), 1, ""));
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        bytes memory adminRole = roleData(address(target), CERTIFY_ADMIN, members(A));
        bytes memory administered = roleData(address(target), CERTIFY, members(B));
        assertEq(kind.check(rules, roleSetPair(administered, adminRole), adminRole), "authority is not a Safe");
        assertEq(kind.check(rules, new Resource[](0), adminRole), "");
        bytes memory safeAdmin = roleData(address(target), CERTIFY_ADMIN, members(safe));
        assertEq(kind.check(rules, roleSetPair(administered, safeAdmin), safeAdmin), "");
    }

    function testCheckIgnoresAdministeredRoleDeclaredOnAnotherTargetUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY, CERTIFY_ADMIN);
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        bytes memory adminRole = roleData(address(target), CERTIFY_ADMIN, members(A));
        bytes memory elsewhere = roleData(address(enumerable), CERTIFY, members(B));
        assertEq(kind.check(rules, roleSetPair(elsewhere, adminRole), adminRole), "");
    }

    function testCheckCountsRoleSetsOfAnotherRoleSetKindInstanceUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY, CERTIFY_ADMIN);
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        bytes memory adminRole = roleData(address(target), CERTIFY_ADMIN, members(A));
        Resource[] memory resources = roleSetPair(roleData(address(target), CERTIFY, members(B)), adminRole);
        resources[0].kind = new RoleSetResourceKind();
        assertEq(kind.check(rules, resources, adminRole), "authority is not a Safe");
    }

    function testCheckIgnoresResourcesOfOtherKindsUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY, CERTIFY_ADMIN);
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        bytes memory adminRole = roleData(address(target), CERTIFY_ADMIN, members(A));
        Resource[] memory resources = roleSetPair(roleData(address(target), CERTIFY, members(B)), adminRole);
        resources[0].kind = new MockObservationEchoResourceKind();
        assertEq(kind.check(rules, resources, adminRole), "");
    }

    function testCheckAcceptsNonSafeMembersOfAdministeredRoleUnderAuthorityIsSafe() external {
        target.setRoleAdmin(CERTIFY, CERTIFY_ADMIN);
        target.setRoleAdmin(CERTIFY_ADMIN, CERTIFY_ADMIN);
        SafetyRule[] memory rules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.authorityIsSafe());
        bytes memory adminRole = roleData(address(target), CERTIFY_ADMIN, members(A));
        bytes memory administered = roleData(address(target), CERTIFY, members(B));
        assertEq(kind.check(rules, roleSetPair(administered, adminRole), administered), "");
    }

    function testCheckIgnoresRulesThatDoNotApplyToRoleSets() external view {
        SafetyRule[] memory rules = new SafetyRule[](3);
        rules[0] = LibSafetyRuleBuild.minSafeThreshold(type(uint256).max);
        rules[1] = LibSafetyRuleBuild.minTimelockDelay(type(uint256).max);
        rules[2] = LibSafetyRuleBuild.timelockExecutorOpen();
        assertEq(kind.check(rules, new Resource[](0), data(address(target), members(A, B, C))), "");
    }

    function testCheckAcceptsEmptyMembersUnderEveryRule() external view {
        assertEq(
            kind.check(LibSafetyRuleBuild.everyKind(A), new Resource[](0), data(address(target), new address[](0))), ""
        );
    }
}
