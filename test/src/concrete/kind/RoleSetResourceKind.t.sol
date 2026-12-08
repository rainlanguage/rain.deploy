// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../../src/interface/IResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockAccessControl} from "../../../concrete/MockAccessControl.sol";

contract RoleSetResourceKindTest is Test {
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

    function testObserveReadsHeldPerMemberInDeclarationOrder() external {
        grant(B);
        bool[] memory held = new bool[](3);
        held[1] = true;
        assertEq(kind.observe(data(address(target), members(A, B, C))), abi.encode(held));
    }

    function testPlanAllHeldPlansNoCalls() external {
        grant(A);
        grant(B);
        grant(C);
        assertEq(kind.plan("token", data(address(target), members(A, B, C))).length, 0);
    }

    function testPlanNoMembersPlansNoCalls() external view {
        assertEq(kind.plan("token", data(address(target), new address[](0))).length, 0);
    }

    function testPlanMissingMembersPlansOneGrantEachInDeclarationOrder() external {
        grant(B);
        PlannedCall[] memory calls = kind.plan("token", data(address(target), members(C, B, A)));
        assertEq(calls.length, 2);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Grant));
        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Grant));
        assertFalse(calls[0].timelocked);
        assertFalse(calls[1].timelocked);
        assertEq(calls[0].target, address(target));
        assertEq(calls[1].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, C)));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, A)));
        assertEq(calls[0].description, "grant MINTER on token to 0x00000000000000000000000000000000000000c3");
        assertEq(calls[1].description, "grant MINTER on token to 0x00000000000000000000000000000000000000a1");
    }

    function testPlanNeverRevokesUndeclaredHolder() external {
        grant(C);
        PlannedCall[] memory calls = kind.plan("token", data(address(target), new address[](0)));
        assertEq(calls.length, 0);
    }

    function testPlannedGrantsConvergeToNoCalls() external {
        PlannedCall[] memory calls = kind.plan("token", data(address(target), members(A, B, C)));
        assertEq(calls.length, 3);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(ADMIN);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        assertEq(kind.plan("token", data(address(target), members(A, B, C))).length, 0);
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
