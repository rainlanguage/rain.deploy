// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateDescribePlanTest is Test {
    function call(address timelock, address target, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: timelock,
            target: target,
            data: "",
            description: description,
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
    }

    function testDescribePlanNoCallsIsNoChanges() external pure {
        assertEq(LibDeclaredState.describePlan(new PlannedCall[](0)), "no changes");
    }

    function testDescribePlanSingleCallIsOneNumberedLine() external pure {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call(address(0), address(0xAbC), "transfer ownership of vault");
        assertEq(
            LibDeclaredState.describePlan(calls),
            "1. transfer ownership of vault (0x0000000000000000000000000000000000000aBc)\n"
        );
    }

    function testDescribePlanNumbersEveryCallWithTimelock() external pure {
        PlannedCall[] memory calls = new PlannedCall[](4);
        calls[0] = call(address(0), address(1), "a");
        calls[1] = call(address(0x1111), address(2), "b");
        calls[2] = call(address(0), address(3), "c");
        calls[3] = call(address(0x2222), address(4), "d");
        assertEq(
            LibDeclaredState.describePlan(calls),
            string.concat(
                "1. a (0x0000000000000000000000000000000000000001)\n",
                "2. [timelock 0x0000000000000000000000000000000000001111] b (0x0000000000000000000000000000000000000002)\n",
                "3. c (0x0000000000000000000000000000000000000003)\n",
                "4. [timelock 0x0000000000000000000000000000000000002222] d (0x0000000000000000000000000000000000000004)\n"
            )
        );
    }
}
