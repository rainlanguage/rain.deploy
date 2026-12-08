// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../../src/interface/IResourceKind.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../../src/concrete/kind/OwnerResourceKind.sol";
import {MockOwnable} from "../../../concrete/MockOwnable.sol";

contract OwnerResourceKindTest is Test {
    address internal constant CURRENT = address(0xC0);
    address internal constant DECLARED = address(0xD0);

    OwnerResourceKind internal kind;
    MockOwnable internal target;

    function setUp() public {
        kind = new OwnerResourceKind();
        target = new MockOwnable(CURRENT);
    }

    function data(address targetAddress, address owner) internal pure returns (bytes memory) {
        return abi.encode(OwnerDeclaration({target: targetAddress, owner: owner}));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("vault", OwnerDeclaration({target: address(target), owner: DECLARED}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault");
        assertEq(resource.data, data(address(target), DECLARED));
    }

    function testNameIsOwner() external view {
        assertEq(kind.name(), "owner");
    }

    function testObserveReadsCurrentOwner() external view {
        assertEq(kind.observe(data(address(target), DECLARED)), abi.encode(CURRENT));
    }

    function testPlanMatchedOwnerPlansNoCalls() external view {
        assertEq(kind.plan("vault", data(address(target), CURRENT)).length, 0);
    }

    function testPlanDriftedOwnerPlansOneTransfer() external view {
        PlannedCall[] memory calls = kind.plan("vault", data(address(target), DECLARED));
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Transfer));
        assertFalse(calls[0].timelocked);
        assertEq(calls[0].target, address(target));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED)));
        assertEq(
            calls[0].description, "transfer ownership of vault to 0x00000000000000000000000000000000000000d0"
        );
    }

    function testPlannedTransferConvergesToNoCalls() external {
        PlannedCall[] memory calls = kind.plan("vault", data(address(target), DECLARED));
        vm.prank(CURRENT);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(target.owner(), DECLARED);
        assertEq(kind.plan("vault", data(address(target), DECLARED)).length, 0);
    }

    function testDescribeIsTransferDescription() external view {
        assertEq(
            kind.describe("vault", data(address(target), DECLARED)),
            "transfer ownership of vault to 0x00000000000000000000000000000000000000d0"
        );
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0), DECLARED)), "zero target");
    }

    function testCheckRefusesZeroOwner() external view {
        assertEq(kind.check(data(address(target), address(0))), "zero owner");
    }

    function testCheckRefusesZeroTargetBeforeZeroOwner() external view {
        assertEq(kind.check(data(address(0), address(0))), "zero target");
    }

    function testCheckAcceptsNonZeroTargetAndOwner() external view {
        assertEq(kind.check(data(address(target), DECLARED)), "");
    }
}
