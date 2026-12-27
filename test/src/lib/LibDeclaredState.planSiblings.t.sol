// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockSiblingsEchoResourceKind} from "../../concrete/MockSiblingsEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

contract LibDeclaredStatePlanSiblingsTest is Test {
    function externalPlan(DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function handed(PlannedCall memory call) internal pure returns (bytes[] memory) {
        return abi.decode(call.data, (bytes[]));
    }

    function testPlanHandsEachResourceTheDataOfEveryOtherResourceOfItsKind() external {
        MockSiblingsEchoResourceKind kind = new MockSiblingsEchoResourceKind();
        MockSiblingsEchoResourceKind otherKind = new MockSiblingsEchoResourceKind();
        Resource[] memory resources = new Resource[](5);
        resources[0] = kind.resource("first", hex"01");
        resources[1] = otherKind.resource("alone", hex"02");
        resources[2] = kind.resource("second", hex"03");
        resources[3] = kind.resource("third", hex"04");
        resources[4] = new MockPlannedCallsResourceKind().declaringSafe("root safe", address(0x5AFE));

        PlannedCall[] memory calls =
        this.externalPlan(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: address(0x5AFE),
                resources: resources,
                dataSources: new DataSource[](0)
            })
        )
        .calls;

        assertEq(calls.length, 4);
        assertEq(calls[0].description, "first");
        assertEq(calls[1].description, "alone");
        assertEq(calls[2].description, "second");
        assertEq(calls[3].description, "third");

        bytes[] memory ofFirst = handed(calls[0]);
        assertEq(ofFirst.length, 2);
        assertEq(ofFirst[0], hex"03");
        assertEq(ofFirst[1], hex"04");

        assertEq(handed(calls[1]).length, 0);

        bytes[] memory ofSecond = handed(calls[2]);
        assertEq(ofSecond.length, 2);
        assertEq(ofSecond[0], hex"01");
        assertEq(ofSecond[1], hex"04");

        bytes[] memory ofThird = handed(calls[3]);
        assertEq(ofThird.length, 2);
        assertEq(ofThird[0], hex"01");
        assertEq(ofThird[1], hex"03");
    }
}
