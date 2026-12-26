// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {BeaconProxy} from "@openzeppelin-contracts-5.7.0/proxy/beacon/BeaconProxy.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../src/lib/LibEdge.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {
    CloneInitialisationDeclaration,
    CloneInitialisationResourceKind
} from "../../../src/concrete/kind/CloneInitialisationResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {LibTimelockController} from "../../../src/lib/LibTimelockController.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MockAccessControlEnumerable} from "../../concrete/MockAccessControlEnumerable.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";
import {MockInitializable} from "../../concrete/MockInitializable.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

contract LibDeclaredStatePlanTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    uint256 internal constant TIMELOCK_DELAY = 1 days;
    bytes32 internal constant X = keccak256("x");
    bytes32 internal constant Y = keccak256("y");

    MockPlannedCallsResourceKind internal kind;

    function setUp() public {
        kind = new MockPlannedCallsResourceKind();
    }

    function externalPlan(DeclaredState memory declared) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function none() internal pure returns (bytes32[] memory) {
        return new bytes32[](0);
    }

    function call(uint160 id, bytes32[] memory uses, bytes32[] memory creates, bytes32[] memory destroys)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: address(0),
            target: address(id),
            data: abi.encode(id),
            description: vm.toString(uint256(id)),
            uses: uses,
            creates: creates,
            destroys: destroys
        });
    }

    function call(uint160 id) internal pure returns (PlannedCall memory) {
        return call(id, none(), none(), none());
    }

    function calls(PlannedCall memory only) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory list = new PlannedCall[](1);
        list[0] = only;
        return list;
    }

    function calls(PlannedCall memory first, PlannedCall memory second) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory list = new PlannedCall[](2);
        list[0] = first;
        list[1] = second;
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

    function state(Resource[] memory declared) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](declared.length + 1);
        for (uint256 i = 0; i < declared.length; i++) {
            resources[i] = declared[i];
        }
        resources[declared.length] = kind.declaringSafe("root safe", ROOT_SAFE);
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
        });
    }

    function state(Resource memory only) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = only;
        return state(resources);
    }

    function state(Resource memory first, Resource memory second) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = first;
        resources[1] = second;
        return state(resources);
    }

    function ids(uint160 a) internal pure returns (uint160[] memory) {
        uint160[] memory list = new uint160[](1);
        list[0] = a;
        return list;
    }

    function ids(uint160 a, uint160 b) internal pure returns (uint160[] memory) {
        uint160[] memory list = new uint160[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function assertIds(PlannedCall[] memory planned, uint160[] memory expected) internal pure {
        assertEq(planned.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(planned[i].target, address(expected[i]));
            assertEq(planned[i].data, abi.encode(expected[i]));
        }
    }

    function execute(PlannedCall[] memory planned) internal {
        for (uint256 i = 0; i < planned.length; i++) {
            vm.prank(ROOT_SAFE);
            (bool success,) = planned[i].target.call(planned[i].data);
            assertTrue(success);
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
        DeclaredState memory declared = DeclaredState({
            chainId: 1, rootSafe: ROOT_SAFE, resources: new Resource[](0), dataSources: new DataSource[](0)
        });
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

    function testPlanRootSafeDeclarationAlonePlansNoCalls() external view {
        DeclaredState memory declared = state(new Resource[](0));
        assertEq(declared.resources.length, 1);
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanResourcesWithNoCallsPlanNoCalls() external view {
        DeclaredState memory declared =
            state(kind.resource("a", "", new PlannedCall[](0)), kind.resource("b", "", new PlannedCall[](0)));
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanCheckRefusalRevertsWithLabelAndReason() external {
        DeclaredState memory declared = state(kind.resource("vault", "zero owner", calls(call(1))));
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "vault", "zero owner"));
        this.externalPlan(declared);
    }

    function testPlanCheckRefusalOfLaterResourceReverts() external {
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(call(1))), kind.resource("second", "duplicate member", calls(call(2)))
        );
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "second", "duplicate member")
        );
        this.externalPlan(declared);
    }

    function testPlanKeepsEveryCallFieldOfASingleCall() external view {
        PlannedCall memory only = PlannedCall({
            timelock: address(0x7100),
            target: address(0xABC),
            data: hex"deadbeef",
            description: "revoke something",
            uses: LibEdge.one(X),
            creates: LibEdge.one(Y),
            destroys: LibEdge.two(X, Y)
        });
        PlannedCall[] memory planned =
        this.externalPlan(state(kind.resource("a", "", calls(only)), kind.declaring("timelock", only.timelock))).calls;
        assertEq(planned.length, 1);
        assertEq(planned[0].timelock, address(0x7100));
        assertEq(planned[0].target, address(0xABC));
        assertEq(planned[0].data, hex"deadbeef");
        assertEq(planned[0].description, "revoke something");
        assertEq(planned[0].uses, LibEdge.one(X));
        assertEq(planned[0].creates, LibEdge.one(Y));
        assertEq(planned[0].destroys, LibEdge.two(X, Y));
    }

    function testPlanZeroRootSafeReverts() external {
        DeclaredState memory declared = state(kind.resource("a", "", calls(call(1))));
        declared.rootSafe = address(0);
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalPlan(declared);
    }

    function testPlanZeroRootSafeRevertsWithNoResources() external {
        DeclaredState memory declared = DeclaredState({
            chainId: block.chainid, rootSafe: address(0), resources: new Resource[](0), dataSources: new DataSource[](0)
        });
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

    function testPlanRunsCreatorBeforeUserDeclaredFirst() external view {
        DeclaredState memory declared = state(
            kind.resource("user", "", calls(call(1, LibEdge.one(X), none(), none()))),
            kind.resource("creator", "", calls(call(2, none(), LibEdge.one(X), none())))
        );
        assertIds(this.externalPlan(declared).calls, ids(2, 1));
    }

    function testPlanRunsUserBeforeDestroyerDeclaredFirst() external view {
        DeclaredState memory declared = state(
            kind.resource("destroyer", "", calls(call(1, none(), none(), LibEdge.one(X)))),
            kind.resource("user", "", calls(call(2, LibEdge.one(X), none(), none())))
        );
        assertIds(this.externalPlan(declared).calls, ids(2, 1));
    }

    function testPlanUnrelatedEdgesDoNotReorder() external view {
        DeclaredState memory declared = state(
            kind.resource("user", "", calls(call(1, LibEdge.one(X), none(), LibEdge.one(X)))),
            kind.resource("other", "", calls(call(2, none(), LibEdge.one(Y), LibEdge.one(Y))))
        );
        assertIds(this.externalPlan(declared).calls, ids(1, 2));
    }

    function testPlanUnrelatedCallsKeepDeclarationOrderAroundADependency() external view {
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(call(10), call(11, LibEdge.one(X), none(), none()), call(12))),
            kind.resource("second", "", calls(call(13, none(), LibEdge.one(X), none()), call(14)))
        );
        uint160[] memory expected = new uint160[](5);
        expected[0] = 10;
        expected[1] = 12;
        expected[2] = 13;
        expected[3] = 11;
        expected[4] = 14;
        assertIds(this.externalPlan(declared).calls, expected);
    }

    function testPlanCallsWithoutEdgesKeepDeclarationOrderAcrossResources() external view {
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(call(30), call(10), call(20))),
            kind.resource("second", "", calls(call(5), call(40)))
        );
        uint160[] memory expected = new uint160[](5);
        expected[0] = 30;
        expected[1] = 10;
        expected[2] = 20;
        expected[3] = 5;
        expected[4] = 40;
        assertIds(this.externalPlan(declared).calls, expected);
    }

    function testPlanCallUsingAndDestroyingItsOwnEdgeIsNoCycle() external view {
        DeclaredState memory declared =
            state(kind.resource("self", "", calls(call(1, LibEdge.one(X), LibEdge.one(X), LibEdge.one(X)))));
        assertIds(this.externalPlan(declared).calls, ids(1));
    }

    function testPlanCreateUseCycleRevertsNamingExactlyItsCalls() external {
        DeclaredState memory declared = state(
            kind.resource(
                "cycle",
                "",
                calls(
                    call(1),
                    call(2, LibEdge.one(Y), LibEdge.one(X), none()),
                    call(3, LibEdge.one(X), LibEdge.one(Y), none())
                )
            ),
            kind.resource("unrelated", "", calls(call(4)))
        );
        string[] memory cycle = new string[](2);
        cycle[0] = "2";
        cycle[1] = "3";
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.CallOrderCycle.selector, cycle));
        this.externalPlan(declared);
    }

    function testPlanUseDestroyCycleRevertsNamingExactlyItsCalls() external {
        DeclaredState memory declared = state(
            kind.resource("first", "", calls(call(7, LibEdge.one(X), none(), LibEdge.one(Y)))),
            kind.resource("second", "", calls(call(8), call(9, LibEdge.one(Y), none(), LibEdge.one(X))))
        );
        string[] memory cycle = new string[](2);
        cycle[0] = "7";
        cycle[1] = "9";
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.CallOrderCycle.selector, cycle));
        this.externalPlan(declared);
    }

    function testPlanRootSafeRevokingItsOwnAdminRoleRunsAfterSiblingsUsingIt() external {
        bytes32 minter = keccak256("MINTER");
        address c = address(0xC3);
        address d = address(0xD4);
        address e = address(0xE5);
        MockAccessControlEnumerable token = new MockAccessControlEnumerable(ROOT_SAFE);
        vm.startPrank(ROOT_SAFE);
        token.grantRole(bytes32(0), c);
        token.grantRole(minter, e);
        vm.stopPrank();

        RoleSetResourceKind roleSetKind = new RoleSetResourceKind();
        address[] memory admins = new address[](1);
        admins[0] = d;
        DeclaredState memory declared = state(
            roleSetKind.resource(
                "token",
                RoleSetDeclaration({
                    target: address(token),
                    roleName: "ADMIN",
                    role: bytes32(0),
                    adminRole: token.DEFAULT_ADMIN_ROLE(),
                    members: admins
                })
            ),
            roleSetKind.resource(
                "token",
                RoleSetDeclaration({
                    target: address(token),
                    roleName: "MINTER",
                    role: minter,
                    adminRole: token.DEFAULT_ADMIN_ROLE(),
                    members: new address[](0)
                })
            )
        );
        PlannedCall[] memory planned = this.externalPlan(declared).calls;

        assertEq(planned.length, 4);
        assertEq(planned[0].data, abi.encodeCall(IAccessControl.grantRole, (bytes32(0), d)));
        assertEq(planned[1].data, abi.encodeCall(IAccessControl.revokeRole, (bytes32(0), c)));
        assertEq(planned[2].data, abi.encodeCall(IAccessControl.revokeRole, (minter, e)));
        assertEq(planned[3].data, abi.encodeCall(IAccessControl.revokeRole, (bytes32(0), ROOT_SAFE)));
        assertEq(planned[3].destroys, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(token), bytes32(0))));

        execute(planned);
        assertFalse(token.hasRole(bytes32(0), ROOT_SAFE));
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanOwnerTransferAwayFromRootSafeRunsAfterCallsUsingTheOwnership() external {
        address newOwner = address(0xD0);
        address declaredImplementation = address(new MockImplementation());
        UpgradeableBeacon beacon = new UpgradeableBeacon(address(new MockImplementation()), ROOT_SAFE);
        DeclaredState memory declared = state(
            new OwnerResourceKind().resource("beacon", OwnerDeclaration({target: address(beacon), owner: newOwner})),
            new BeaconImplementationResourceKind()
                .resource(
                    "beacon",
                    BeaconImplementationDeclaration({
                    beacon: address(beacon),
                    beaconCodehash: address(beacon).codehash,
                    implementation: declaredImplementation
                })
                )
        );
        PlannedCall[] memory planned = this.externalPlan(declared).calls;

        assertEq(planned.length, 2);
        assertEq(planned[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation)));
        assertEq(planned[1].data, abi.encodeCall(Ownable.transferOwnership, (newOwner)));

        execute(planned);
        assertEq(beacon.implementation(), declaredImplementation);
        assertEq(beacon.owner(), newOwner);
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function externalPlanWith(Vm source, DeclaredState memory declared)
        external
        view
        returns (DeclaredStatePlan memory)
    {
        return LibDeclaredState.plan(source, declared, LibDeclaredState.expectedStateHash(declared));
    }

    function testPlanCloneInitRunsAfterTheBeaconUpgradeToItsDeclaredImplementation() external {
        address declaredImplementation = address(new MockInitializable());
        UpgradeableBeacon beacon = new UpgradeableBeacon(address(new MockImplementation()), ROOT_SAFE);
        address proxy = address(new BeaconProxy(address(beacon), ""));
        DeclaredState memory declared = state(
            new CloneInitialisationResourceKind()
                .resource(
                    "clone",
                    CloneInitialisationDeclaration({
                    target: proxy,
                    beacon: address(beacon),
                    implementation: declaredImplementation,
                    initializeCall: abi.encodeCall(MockInitializable.initialize, (7))
                })
                ),
            new BeaconImplementationResourceKind()
                .resource(
                    "beacon",
                    BeaconImplementationDeclaration({
                    beacon: address(beacon),
                    beaconCodehash: address(beacon).codehash,
                    implementation: declaredImplementation
                })
                )
        );
        PlannedCall[] memory planned = this.externalPlan(declared).calls;

        assertEq(planned.length, 2);
        assertEq(planned[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation)));
        assertEq(planned[1].data, abi.encodeCall(MockInitializable.initialize, (7)));

        execute(planned);
        assertEq(MockInitializable(proxy).value(), 7);
        assertEq(this.externalPlan(declared).calls.length, 0);
    }

    function testPlanWrongTimelockCodehashRevertsTimelockCodehashMismatch() external {
        address declaredImplementation = address(new MockImplementation());
        UpgradeableBeacon beacon = new UpgradeableBeacon(address(new MockImplementation()), ROOT_SAFE);
        Resource memory upgrade = new BeaconImplementationResourceKind()
            .resource(
                "beacon",
                BeaconImplementationDeclaration({
                beacon: address(beacon),
                beaconCodehash: address(beacon).codehash,
                implementation: declaredImplementation
            })
            );
        address[] memory proposers = new address[](1);
        proposers[0] = ROOT_SAFE;
        address[] memory executors = new address[](1);
        TimelockController timelock = new TimelockController(TIMELOCK_DELAY, proposers, executors, address(0));
        TimelockResourceKind timelockKind = new TimelockResourceKind();
        TimelockDeclaration memory declaration = TimelockDeclaration({
            timelock: address(timelock),
            codehash: address(timelock).codehash,
            minDelay: TIMELOCK_DELAY,
            proposers: proposers,
            executors: executors,
            cancellers: proposers
        });
        Vm subgraph = LibSubgraphSnapshotFile.write(
            "plan-wrong-timelock-codehash",
            block.number,
            LibSubgraphSnapshotFile.indexedTarget(address(timelock)),
            "",
            ""
        );
        assertEq(
            this.externalPlanWith(subgraph, state(upgrade, timelockKind.resource("governance", declaration))).calls
                .length,
            1
        );

        bytes32 wrong = address(beacon).codehash;
        declaration.codehash = wrong;
        DeclaredState memory declared = state(upgrade, timelockKind.resource("governance", declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                address(timelock),
                wrong,
                keccak256(address(timelock).code)
            )
        );
        this.externalPlanWith(subgraph, declared);
    }
}
