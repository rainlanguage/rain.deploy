// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

contract LibDeclaredStatePlanTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

    MockPlannedCallsResourceKind internal kind;

    function setUp() public {
        kind = new MockPlannedCallsResourceKind();
    }

    function externalPlan(DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, declared);
    }

    function call(CallOrdering ordering, uint160 id) internal pure returns (PlannedCall memory) {
        return PlannedCall({
            ordering: ordering,
            timelock: address(0),
            target: address(id),
            data: abi.encode(id),
            description: vm.toString(uint256(id))
        });
    }

    function calls(PlannedCall memory only) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory list = new PlannedCall[](1);
        list[0] = only;
        return list;
    }

    function calls(PlannedCall memory first, PlannedCall memory second, PlannedCall memory third)
        internal
        pure
        returns (PlannedCall[] memory)
    {
        PlannedCall[] memory list = new PlannedCall[](3);
        list[0] = first;
        list[1] = second;
        list[2] = third;
        return list;
    }

    function state(Resource memory only) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = only;
        return DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources});
    }

    function state(Resource memory first, Resource memory second) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = first;
        resources[1] = second;
        return DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources});
    }

    function assertIds(PlannedCall[] memory planned, uint160[] memory ids) internal pure {
        assertEq(planned.length, ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            assertEq(planned[i].target, address(ids[i]));
            assertEq(planned[i].data, abi.encode(ids[i]));
        }
    }

    function testPlanWrongChainReverts() external {
        DeclaredState memory declared = state(kind.resource("a", "", new PlannedCall[](0)));
        declared.chainId = block.chainid + 1;
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, block.chainid + 1, block.chainid)
        );
        this.externalPlan(declared);
    }

    function testPlanWrongChainRevertsWithNoResources() external {
        DeclaredState memory declared = DeclaredState({chainId: 1, rootSafe: ROOT_SAFE, resources: new Resource[](0)});
        vm.chainId(8453);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, 1, 8453));
        this.externalPlan(declared);
    }

    function testPlanWrongChainRevertsBeforeCheck() external {
        DeclaredState memory declared = state(kind.resource("a", "refused", new PlannedCall[](0)));
        declared.chainId = 0;
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, 0, block.chainid));
        this.externalPlan(declared);
    }

    function testPlanNoResourcesPlansNoCalls() external view {
        DeclaredState memory declared =
            DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: new Resource[](0)});
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanResourcesWithNoCallsPlanNoCalls() external view {
        DeclaredState memory declared =
            state(kind.resource("a", "", new PlannedCall[](0)), kind.resource("b", "", new PlannedCall[](0)));
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanCheckRefusalRevertsWithLabelAndReason() external {
        DeclaredState memory declared = state(kind.resource("vault", "zero owner", calls(call(CallOrdering.Init, 1))));
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "vault", "zero owner"));
        this.externalPlan(declared);
    }

    function testPlanCheckRefusalOfLaterResourceReverts() external {
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(call(CallOrdering.Init, 1))),
            kind.resource("second", "duplicate member", calls(call(CallOrdering.Grant, 2)))
        );
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "second", "duplicate member")
        );
        this.externalPlan(declared);
    }

    function testPlanKeepsEveryCallFieldOfASingleCall() external view {
        PlannedCall memory only = PlannedCall({
            ordering: CallOrdering.Revoke,
            timelock: address(0x7100),
            target: address(0xABC),
            data: hex"deadbeef",
            description: "revoke something"
        });
        PlannedCall[] memory planned = this.externalPlan(state(kind.resource("a", "", calls(only)))).calls;
        assertEq(planned.length, 1);
        assertEq(uint256(planned[0].ordering), uint256(CallOrdering.Revoke));
        assertEq(planned[0].timelock, address(0x7100));
        assertEq(planned[0].target, address(0xABC));
        assertEq(planned[0].data, hex"deadbeef");
        assertEq(planned[0].description, "revoke something");
    }

    function testPlanOrdersInitUpgradeBindGrantRevokeTransfer() external view {
        DeclaredState memory declared = state(
            kind.resource(
                "first",
                "",
                calls(call(CallOrdering.Transfer, 6), call(CallOrdering.Revoke, 5), call(CallOrdering.Grant, 4))
            ),
            kind.resource(
                "second",
                "",
                calls(call(CallOrdering.Bind, 3), call(CallOrdering.Upgrade, 2), call(CallOrdering.Init, 1))
            )
        );
        uint160[] memory ids = new uint160[](6);
        for (uint160 i = 0; i < 6; i++) {
            ids[i] = i + 1;
        }
        PlannedCall[] memory planned = this.externalPlan(declared).calls;
        assertIds(planned, ids);
        for (uint256 i = 0; i < 6; i++) {
            assertEq(uint256(planned[i].ordering), i);
        }
    }

    function testPlanKeepsDeclarationOrderWithinAClass() external view {
        DeclaredState memory declared = state(
            kind.resource(
                "first",
                "",
                calls(call(CallOrdering.Grant, 10), call(CallOrdering.Init, 20), call(CallOrdering.Grant, 11))
            ),
            kind.resource(
                "second",
                "",
                calls(call(CallOrdering.Grant, 12), call(CallOrdering.Init, 21), call(CallOrdering.Init, 22))
            )
        );
        uint160[] memory ids = new uint160[](6);
        ids[0] = 20;
        ids[1] = 21;
        ids[2] = 22;
        ids[3] = 10;
        ids[4] = 11;
        ids[5] = 12;
        assertIds(this.externalPlan(declared).calls, ids);
    }

    function testPlanZeroRootSafeReverts() external {
        DeclaredState memory declared = state(kind.resource("a", "", calls(call(CallOrdering.Init, 1))));
        declared.rootSafe = address(0);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalPlan(declared);
    }

    function testPlanZeroRootSafeRevertsWithNoResources() external {
        DeclaredState memory declared =
            DeclaredState({chainId: block.chainid, rootSafe: address(0), resources: new Resource[](0)});
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalPlan(declared);
    }

    function testPlanZeroRootSafeRevertsBeforeCheck() external {
        DeclaredState memory declared = state(kind.resource("a", "refused", new PlannedCall[](0)));
        declared.rootSafe = address(0);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalPlan(declared);
    }

    function testPlanWrongChainRevertsBeforeZeroRootSafe() external {
        DeclaredState memory declared = state(kind.resource("a", "", new PlannedCall[](0)));
        declared.chainId = block.chainid + 1;
        declared.rootSafe = address(0);
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, block.chainid + 1, block.chainid)
        );
        this.externalPlan(declared);
    }

    function testPlanOrderingIgnoresTimelock() external view {
        PlannedCall memory transfer = call(CallOrdering.Transfer, 3);
        PlannedCall memory grant = call(CallOrdering.Grant, 2);
        PlannedCall memory init = call(CallOrdering.Init, 1);
        transfer.timelock = address(0x7100);
        init.timelock = address(0x7200);
        PlannedCall memory grantLater = call(CallOrdering.Grant, 4);
        grantLater.timelock = address(0x7100);
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(transfer, grant, init)), kind.resource("second", "", calls(grantLater))
        );
        PlannedCall[] memory planned = this.externalPlan(declared).calls;
        uint160[] memory ids = new uint160[](4);
        ids[0] = 1;
        ids[1] = 2;
        ids[2] = 4;
        ids[3] = 3;
        assertIds(planned, ids);
        assertEq(planned[0].timelock, address(0x7200));
        assertEq(planned[1].timelock, address(0));
        assertEq(planned[2].timelock, address(0x7100));
        assertEq(planned[3].timelock, address(0x7100));
    }
}
