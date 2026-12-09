// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockAccessControl} from "../../../concrete/MockAccessControl.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract RoleSetResourceKindTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant ADMIN = address(0xAD);
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB2);
    address internal constant C = address(0xC3);
    bytes32 internal constant ROLE = keccak256("MINTER");

    RoleSetResourceKind internal kind;
    MockAccessControl internal target;

    function setUp() public {
        kind = new RoleSetResourceKind();
        target = new MockAccessControl(ADMIN);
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
        return kind.plan(ROOT_SAFE, label, declared, LibDeclaredState.observe(kind.observe(declared)));
    }

    function testObserveIsOneHasRolePerMemberInDeclarationOrder() external view {
        Observation[] memory observations = kind.observe(data(address(target), members(C, A, B)));
        address[] memory expected = members(C, A, B);
        assertEq(observations.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(observations[i].target, address(target));
            assertEq(observations[i].data, abi.encodeCall(IAccessControl.hasRole, (ROLE, expected[i])));
        }
    }

    function testObserveNoMembersIsNoReads() external view {
        assertEq(kind.observe(data(address(target), new address[](0))).length, 0);
    }

    function testPlanRevertingHasRoleRaisesObservationRevertedForFirstMember() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declared = data(address(reverting), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declared));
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

    function testPlanObservationRevertedCarriesTheRevertingResult() external {
        bytes memory declared = data(address(target), members(A, B, C));
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declared));
        results[1] = ObservationResult({target: address(0xBAD), data: hex"0102", success: false, returnData: hex"0304"});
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
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Grant));
        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Grant));
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[1].timelock, address(0));
        assertEq(calls[0].target, address(target));
        assertEq(calls[1].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertEq(calls[0].description, "grant MINTER on token to 0x00000000000000000000000000000000000000c3");
        assertEq(calls[1].description, "grant MINTER on token to 0x00000000000000000000000000000000000000a1");
    }

    function testPlanNeverRevokesUndeclaredHolder() external {
        grant(C);
        PlannedCall[] memory calls = planObserved("token", data(address(target), new address[](0)));
        assertEq(calls.length, 0);
    }

    function testPlannedGrantsConvergeToNoCalls() external {
        PlannedCall[] memory calls = planObserved("token", data(address(target), members(A, B, C)));
        assertEq(calls.length, 3);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(ADMIN);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        assertEq(planObserved("token", data(address(target), members(A, B, C))).length, 0);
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
