// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateDescribePlanTest is Test {
    function call(CallOrdering ordering, address timelock, address target, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({ordering: ordering, timelock: timelock, target: target, data: "", description: description});
    }

    function testDescribePlanNoCallsIsNoChanges() external pure {
        assertEq(LibDeclaredState.describePlan(new PlannedCall[](0)), "no changes");
    }

    function testDescribePlanSingleCallIsOneNumberedLine() external pure {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(CallOrdering.RemoveRootAuthority, address(0), address(0xAbC), "transfer ownership of vault");
        assertEq(
            LibDeclaredState.describePlan(calls),
            "1. [remove root authority] transfer ownership of vault (0x0000000000000000000000000000000000000aBc)\n"
        );
    }

    function testDescribePlanNumbersEveryCallWithOrderingAndTimelock() external pure {
        PlannedCall[] memory calls = new PlannedCall[](7);
        calls[0] = call(CallOrdering.Ready, address(0), address(1), "a");
        calls[1] = call(CallOrdering.Ready, address(0x1111), address(2), "b");
        calls[2] = call(CallOrdering.Reference, address(0), address(3), "c");
        calls[3] = call(CallOrdering.AddAuthority, address(0), address(4), "d");
        calls[4] = call(CallOrdering.RemoveAuthority, address(0x2222), address(5), "e");
        calls[5] = call(CallOrdering.RemoveRootAuthority, address(0), address(6), "f");
        calls[6] = call(CallOrdering.Ready, address(0), address(7), "g");
        assertEq(
            LibDeclaredState.describePlan(calls),
            string.concat(
                "1. [ready] a (0x0000000000000000000000000000000000000001)\n",
                "2. [ready, timelock 0x0000000000000000000000000000000000001111] b (0x0000000000000000000000000000000000000002)\n",
                "3. [reference] c (0x0000000000000000000000000000000000000003)\n",
                "4. [add authority] d (0x0000000000000000000000000000000000000004)\n",
                "5. [remove authority, timelock 0x0000000000000000000000000000000000002222] e (0x0000000000000000000000000000000000000005)\n",
                "6. [remove root authority] f (0x0000000000000000000000000000000000000006)\n",
                "7. [ready] g (0x0000000000000000000000000000000000000007)\n"
            )
        );
    }

    function testOrderingNameOfEveryClass() external pure {
        assertEq(LibDeclaredState.orderingName(CallOrdering.Ready), "ready");
        assertEq(LibDeclaredState.orderingName(CallOrdering.Reference), "reference");
        assertEq(LibDeclaredState.orderingName(CallOrdering.AddAuthority), "add authority");
        assertEq(LibDeclaredState.orderingName(CallOrdering.RemoveAuthority), "remove authority");
        assertEq(LibDeclaredState.orderingName(CallOrdering.RemoveRootAuthority), "remove root authority");
    }
}
