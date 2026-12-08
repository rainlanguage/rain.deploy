// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateDescribePlanTest is Test {
    function call(CallOrdering ordering, bool timelocked, address target, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            ordering: ordering, timelocked: timelocked, target: target, data: "", description: description
        });
    }

    function testDescribePlanNoCallsIsNoChanges() external pure {
        assertEq(LibDeclaredState.describePlan(vm, new PlannedCall[](0)), "no changes");
    }

    function testDescribePlanSingleCallIsOneNumberedLine() external pure {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(CallOrdering.Transfer, false, address(0xAbC), "transfer ownership of vault");
        assertEq(
            LibDeclaredState.describePlan(vm, calls),
            "1. [transfer] transfer ownership of vault (0x0000000000000000000000000000000000000aBc)\n"
        );
    }

    function testDescribePlanNumbersEveryCallWithOrderingAndTimelock() external pure {
        PlannedCall[] memory calls = new PlannedCall[](7);
        calls[0] = call(CallOrdering.Init, false, address(1), "a");
        calls[1] = call(CallOrdering.Upgrade, true, address(2), "b");
        calls[2] = call(CallOrdering.Bind, false, address(3), "c");
        calls[3] = call(CallOrdering.Grant, false, address(4), "d");
        calls[4] = call(CallOrdering.Revoke, true, address(5), "e");
        calls[5] = call(CallOrdering.Transfer, false, address(6), "f");
        calls[6] = call(CallOrdering.Init, false, address(7), "g");
        assertEq(
            LibDeclaredState.describePlan(vm, calls),
            string.concat(
                "1. [init] a (0x0000000000000000000000000000000000000001)\n",
                "2. [upgrade, timelocked] b (0x0000000000000000000000000000000000000002)\n",
                "3. [bind] c (0x0000000000000000000000000000000000000003)\n",
                "4. [grant] d (0x0000000000000000000000000000000000000004)\n",
                "5. [revoke, timelocked] e (0x0000000000000000000000000000000000000005)\n",
                "6. [transfer] f (0x0000000000000000000000000000000000000006)\n",
                "7. [init] g (0x0000000000000000000000000000000000000007)\n"
            )
        );
    }

    function testOrderingNameOfEveryClass() external pure {
        assertEq(LibDeclaredState.orderingName(CallOrdering.Init), "init");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Upgrade), "upgrade");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Bind), "bind");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Grant), "grant");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Revoke), "revoke");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Transfer), "transfer");
    }
}
