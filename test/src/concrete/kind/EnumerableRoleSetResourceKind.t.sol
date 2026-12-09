// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {
    EnumerableRoleSetDeclaration,
    EnumerableRoleSetResourceKind
} from "../../../../src/concrete/kind/EnumerableRoleSetResourceKind.sol";
import {MockAccessControlEnumerable} from "../../../concrete/MockAccessControlEnumerable.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract EnumerableRoleSetResourceKindTest is Test {
    address internal constant ROOT = address(0xA0);
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB1);
    address internal constant C = address(0xC1);
    address internal constant D = address(0xD1);
    bytes32 internal constant ROLE = keccak256("MINTER");

    EnumerableRoleSetResourceKind internal kind;
    MockAccessControlEnumerable internal target;

    function setUp() public {
        kind = new EnumerableRoleSetResourceKind();
        target = new MockAccessControlEnumerable(ROOT);
    }

    function data(address targetAddress, address[] memory members) internal pure returns (bytes memory) {
        return abi.encode(
            EnumerableRoleSetDeclaration({target: targetAddress, roleName: "MINTER", role: ROLE, members: members})
        );
    }

    function list(address a, address b) internal pure returns (address[] memory) {
        address[] memory l = new address[](2);
        l[0] = a;
        l[1] = b;
        return l;
    }

    function list(address a, address b, address c) internal pure returns (address[] memory) {
        address[] memory l = new address[](3);
        l[0] = a;
        l[1] = b;
        l[2] = c;
        return l;
    }

    function grant(address account) internal {
        vm.prank(ROOT);
        target.grantRole(ROLE, account);
    }

    function planObserved(address[] memory members) internal view returns (PlannedCall[] memory) {
        bytes memory declaration = data(address(target), members);
        return kind.plan(ROOT, "token", declaration, LibDeclaredState.observe(kind.observe(declaration)));
    }

    function lowerHex(address account) internal pure returns (string memory) {
        return vm.toLowercase(vm.toString(account));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        EnumerableRoleSetDeclaration memory declaration = EnumerableRoleSetDeclaration({
            target: address(target), roleName: "MINTER", role: ROLE, members: list(A, B)
        });
        Resource memory resource = kind.resource("token", declaration);
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "token");
        assertEq(resource.data, data(address(target), list(A, B)));
    }

    function testNameIsEnumerableRoleSet() external view {
        assertEq(kind.name(), "enumerable-role-set");
    }

    function testObserveIsGetRoleMembersOnTarget() external view {
        Observation[] memory observations = kind.observe(data(address(target), list(A, B)));
        assertEq(observations.length, 1);
        assertEq(observations[0].target, address(target));
        assertEq(observations[0].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0), list(A, B))), "zero target");
    }

    function testCheckRefusesDuplicateMember() external view {
        assertEq(kind.check(data(address(target), list(A, B, A))), "duplicate member");
    }

    function testCheckRefusesZeroTargetBeforeDuplicateMember() external view {
        assertEq(kind.check(data(address(0), list(A, A))), "zero target");
    }

    function testCheckAcceptsDistinctMembersAndEmptySet() external view {
        assertEq(kind.check(data(address(target), list(A, B, C))), "");
        assertEq(kind.check(data(address(target), new address[](0))), "");
    }

    function testPlanHeldExactlyPlansNoCalls() external {
        grant(A);
        grant(B);
        assertEq(planObserved(list(B, A)).length, 0);
    }

    function testPlanEmptyRoleGrantsEveryMemberInDeclaredOrder() external view {
        PlannedCall[] memory calls = planObserved(list(C, A));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
    }

    function testPlanGrantsMissingThenRevokesUndeclared() external {
        grant(A);
        grant(B);
        PlannedCall[] memory calls = planObserved(list(B, C, D));
        assertEq(calls.length, 3);

        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Grant));
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[0].description, string.concat("grant MINTER on token to ", lowerHex(C)));

        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Grant));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, D)));

        assertEq(uint256(calls[2].ordering), uint256(CallOrdering.Revoke));
        assertEq(calls[2].timelock, address(0));
        assertEq(calls[2].target, address(target));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, A)));
        assertEq(calls[2].description, string.concat("revoke MINTER on token from ", lowerHex(A)));
    }

    function testPlanEmptyDeclarationRevokesEveryHolder() external {
        grant(A);
        grant(B);
        PlannedCall[] memory calls = planObserved(new address[](0));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, A)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.revokeRole, (ROLE, B)));
    }

    function testPlannedGrantsAndRevokesConvergeToNoCalls() external {
        grant(A);
        grant(B);
        PlannedCall[] memory calls = planObserved(list(B, C, D));
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(ROOT);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        address[] memory held = target.getRoleMembers(ROLE);
        assertEq(held.length, 3);
        assertTrue(target.hasRole(ROLE, B));
        assertTrue(target.hasRole(ROLE, C));
        assertTrue(target.hasRole(ROLE, D));
        assertFalse(target.hasRole(ROLE, A));
        assertEq(planObserved(list(B, C, D)).length, 0);
    }

    function testPlanRevertingReadRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declaration = data(address(reverting), list(A, B));
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT, "token", declaration, results);
    }

    function testPlanObservationRevertedCarriesThePassedResult(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({target: resultTarget, data: resultData, success: false, returnData: returnData});
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT, "token", data(address(target), list(A, B)), results);
    }

    function testDescribeListsExactMembers() external view {
        assertEq(
            kind.describe("token", data(address(target), list(A, B))),
            string.concat("MINTER on token held by exactly [", lowerHex(A), ", ", lowerHex(B), "]")
        );
        assertEq(kind.describe("token", data(address(target), new address[](0))), "MINTER on token held by exactly []");
    }

    function testEmitJsonEscapesRoleNameAndChecksumsAddresses() external view {
        bytes memory declaration = abi.encode(
            EnumerableRoleSetDeclaration({target: address(target), roleName: "a\"b", role: ROLE, members: list(A, B)})
        );
        assertEq(
            kind.emitJson(declaration),
            string.concat(
                "\"target\":\"",
                vm.toString(address(target)),
                "\",\"role\":\"a\\\"b\",\"roleHash\":\"",
                vm.toString(ROLE),
                "\",\"members\":[\"",
                vm.toString(A),
                "\",\"",
                vm.toString(B),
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
}
