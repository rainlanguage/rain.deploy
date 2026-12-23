// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Clones} from "@openzeppelin-contracts-5.7.0/proxy/Clones.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {
    CloneInitialisationDeclaration,
    CloneInitialisationResourceKind,
    INITIALIZABLE_STORAGE
} from "../../../../src/concrete/kind/CloneInitialisationResourceKind.sol";
import {MockInitializable} from "../../../concrete/MockInitializable.sol";
import {SubgraphSourceVm} from "../../../concrete/SubgraphSourceVm.sol";

contract CloneInitialisationResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    uint256 internal constant VALUE = 7;
    address internal constant ROOT = address(0xA0);
    address internal constant BEACON = address(0xBE);
    address internal constant IMPLEMENTATION = address(0x1A);
    string internal constant SUBGRAPH = "test/fixture-subgraph/subgraph.json";

    CloneInitialisationResourceKind internal kind;
    MockInitializable internal clone;

    function setUp() public {
        kind = new CloneInitialisationResourceKind();
        clone = MockInitializable(Clones.clone(address(new MockInitializable())));
    }

    function initializeCall() internal pure returns (bytes memory) {
        return abi.encodeCall(MockInitializable.initialize, (VALUE));
    }

    function declaration(address target) internal pure returns (CloneInitialisationDeclaration memory) {
        return CloneInitialisationDeclaration({
            target: target, beacon: address(0), implementation: address(0), initializeCall: initializeCall()
        });
    }

    function data(address target) internal pure returns (bytes memory) {
        return abi.encode(declaration(target));
    }

    function cloneSet(address source, bytes32[] memory hints) internal view returns (ObservationResult memory) {
        return ObservationResult({
            form: ObservationForm.SubgraphSet,
            target: source,
            data: abi.encode(kind.CLONES()),
            success: true,
            returnData: abi.encode(hints)
        });
    }

    function observed(bytes memory encoded, bytes32[] memory hints) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(encoded));
        results[1] = cloneSet(results[1].target, hints);
        return results;
    }

    function planObserved(bytes memory encoded) internal view returns (PlannedCall[] memory) {
        return kind.plan(ROOT, STATE_HASH, "clone", encoded, new bytes[](0), observed(encoded, new bytes32[](0)));
    }

    function externalPlan(Vm subgraphVm, DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(subgraphVm, state);
    }

    function slotResult(bytes32 word) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](2);
        results[0] = ObservationResult({
            form: ObservationForm.StorageRead,
            target: address(clone),
            data: abi.encode(INITIALIZABLE_STORAGE),
            success: true,
            returnData: abi.encode(word)
        });
        results[1] = cloneSet(address(0), new bytes32[](0));
        return results;
    }

    function initDescription() internal view returns (string memory) {
        return string.concat("initialise clone at ", vm.toLowercase(vm.toString(address(clone))));
    }

    function assertInitCall(PlannedCall[] memory calls) internal view {
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(clone));
        assertEq(calls[0].data, initializeCall());
        assertEq(calls[0].description, initDescription());
        assertEq(calls[0].uses.length, 0);
        assertEq(calls[0].creates, LibEdge.one(LibEdge.initialised(address(clone))));
        assertEq(calls[0].destroys.length, 0);
    }

    function testInitializableStorageIsTheErc7201Slot() external pure {
        assertEq(
            INITIALIZABLE_STORAGE,
            keccak256(abi.encode(uint256(keccak256("openzeppelin.storage.Initializable")) - 1))
                & ~bytes32(uint256(0xff))
        );
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("clone", declaration(address(clone)));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "clone");
        assertEq(resource.data, data(address(clone)));
    }

    function testNameIsCloneInitialisation() external view {
        assertEq(kind.name(), "clone-initialisation");
    }

    function testObserveIsTheInitializableSlotThenTheImplementationsCloneSet() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.implementation = IMPLEMENTATION;
        Observation[] memory observations = kind.observe(abi.encode(d));
        assertEq(observations.length, 2);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StorageRead));
        assertEq(observations[0].target, address(clone));
        assertEq(observations[0].data, abi.encode(INITIALIZABLE_STORAGE));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.SubgraphSet));
        assertEq(observations[1].target, IMPLEMENTATION);
        assertEq(observations[1].data, abi.encode(keccak256("clones")));
    }

    function testObserveBeaconedCloneSetIsTheBeacons() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.beacon = BEACON;
        d.implementation = IMPLEMENTATION;
        Observation[] memory observations = kind.observe(abi.encode(d));
        assertEq(observations[1].target, BEACON);
        assertEq(observations[1].data, abi.encode(keccak256("clones")));
    }

    function sourced(address target, address beacon, address implementation) internal pure returns (bytes memory) {
        CloneInitialisationDeclaration memory d = declaration(target);
        d.beacon = beacon;
        d.implementation = implementation;
        return abi.encode(d);
    }

    function one(bytes memory sibling) internal pure returns (bytes[] memory) {
        bytes[] memory list = new bytes[](1);
        list[0] = sibling;
        return list;
    }

    function hinted(address first) internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](1);
        list[0] = bytes32(uint256(uint160(first)));
        return list;
    }

    function planWith(bytes memory encoded, bytes[] memory siblings, bytes32[] memory hints)
        internal
        view
        returns (PlannedCall[] memory)
    {
        return kind.plan(ROOT, STATE_HASH, "clone", encoded, siblings, observed(encoded, hints));
    }

    function assertRefuses(bytes memory encoded, bytes[] memory siblings, address source, address other) internal {
        ObservationResult[] memory results = observed(encoded, hinted(other));
        vm.expectRevert(abi.encodeWithSelector(CloneInitialisationResourceKind.UndeclaredClone.selector, source, other));
        kind.plan(ROOT, STATE_HASH, "clone", encoded, siblings, results);
    }

    function testPlanRefusesAnUndeclaredCloneWithCode() external {
        address other = Clones.clone(address(new MockInitializable()));
        assertRefuses(sourced(address(clone), BEACON, IMPLEMENTATION), new bytes[](0), BEACON, other);
    }

    function testPlanAcceptsACloneASiblingDeclares() external {
        address other = Clones.clone(address(new MockInitializable()));
        assertEq(
            planWith(
                sourced(address(clone), BEACON, IMPLEMENTATION),
                one(sourced(other, BEACON, address(0x2B))),
                hinted(other)
            )
            .length,
            1
        );
    }

    function testPlanRefusesACloneOnlyASiblingOfAnotherSourceDeclares() external {
        address other = Clones.clone(address(new MockInitializable()));
        assertRefuses(
            sourced(address(clone), BEACON, IMPLEMENTATION),
            one(sourced(other, address(0xB2), IMPLEMENTATION)),
            BEACON,
            other
        );
    }

    function testPlanUnbeaconedSiblingMatchesOnTheImplementation() external {
        address other = Clones.clone(address(new MockInitializable()));
        assertEq(
            planWith(
                sourced(address(clone), address(0), IMPLEMENTATION),
                one(sourced(other, address(0), IMPLEMENTATION)),
                hinted(other)
            )
            .length,
            1
        );
        assertRefuses(
            sourced(address(clone), address(0), IMPLEMENTATION),
            one(sourced(other, address(0), address(0x2B))),
            IMPLEMENTATION,
            other
        );
    }

    function testPlanIgnoresACodelessHint() external view {
        assertEq(
            planWith(sourced(address(clone), BEACON, IMPLEMENTATION), new bytes[](0), hinted(address(0xC0DE1E55)))
            .length,
            1
        );
    }

    function testPlanIgnoresItsOwnTargetAsAHint() external view {
        assertEq(
            planWith(sourced(address(clone), BEACON, IMPLEMENTATION), new bytes[](0), hinted(address(clone))).length, 1
        );
    }

    function testPlanFailedCloneSetRaisesObservationReverted(bytes memory returnData) external {
        bytes memory encoded = sourced(address(clone), BEACON, IMPLEMENTATION);
        ObservationResult[] memory results = observed(encoded, new bytes32[](0));
        results[1].success = false;
        results[1].returnData = returnData;
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, BEACON, abi.encode(kind.CLONES()), returnData
            )
        );
        kind.plan(ROOT, STATE_HASH, "clone", encoded, new bytes[](0), results);
    }

    function testPlanRefusesWhenTheSubgraphIsUnavailable() external {
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("clone", declaration(address(clone)));
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: ROOT, resources: resources, dataSources: new DataSource[](0)
        });
        Vm unavailable = Vm(address(new SubgraphSourceVm("")));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(0),
                abi.encode(kind.CLONES()),
                abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, address(0))
            )
        );
        this.externalPlan(unavailable, state);
    }

    function testObservingAnUninitialisedCloneReadsZeroAndWritesNothing() external {
        Observation[] memory observations = kind.observe(data(address(clone)));
        vm.record();
        vm.expectCall(address(clone), "", 0);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), observations);
        (, bytes32[] memory writes) = vm.accesses(address(clone));
        assertEq(writes.length, 0);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(bytes32(0)));
    }

    function testObservingAnInitialisedCloneReadsVersionOne() external {
        clone.initialize(VALUE);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(data(address(clone))));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(bytes32(uint256(1))));
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(data(address(0))), "zero target");
    }

    function testCheckRefusesInitializeCallShorterThanASelector() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbcc";
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckReasonOrderIsTargetThenInitialize() external view {
        CloneInitialisationDeclaration memory d = declaration(address(0));
        d.initializeCall = "";
        assertEq(kind.check(abi.encode(d)), "zero target");
        d.target = address(clone);
        assertEq(kind.check(abi.encode(d)), "no initialize call");
    }

    function testCheckAcceptsFourByteCall() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbccdd";
        assertEq(kind.check(abi.encode(d)), "");
    }

    function testPlanUninitialisedCloneInitialises() external view {
        assertInitCall(planObserved(data(address(clone))));
    }

    function testPlanInitialisedClonePlansNoCalls() external {
        clone.initialize(VALUE);
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlannedInitConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved(data(address(clone)));
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(clone.value(), VALUE);
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlanNonzeroInitializedVersionPlansNoCalls(uint64 version, uint192 high) external view {
        vm.assume(version != 0);
        bytes32 word = bytes32((uint256(high) << 64) | version);
        assertEq(kind.plan(ROOT, STATE_HASH, "clone", data(address(clone)), new bytes[](0), slotResult(word)).length, 0);
    }

    function testPlanZeroInitializedVersionInitialisesWhateverTheHighBits(uint192 high) external view {
        bytes32 word = bytes32(uint256(high) << 64);
        assertInitCall(kind.plan(ROOT, STATE_HASH, "clone", data(address(clone)), new bytes[](0), slotResult(word)));
    }

    function testPlanDisabledInitializersPlansNoCalls() external {
        clone.disableInitializers();
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlanAddsNoGuardCheckForCloneInitialisation() external {
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("clone", declaration(address(clone)));
        DeclaredStatePlan memory planned = this.externalPlan(
            Vm(address(new SubgraphSourceVm(SUBGRAPH))),
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT, resources: resources, dataSources: new DataSource[](0)
            })
        );
        assertInitCall(planned.calls);
        assertEq(planned.checks.length, 0);
    }

    function testDescribeIsInitDescription() external view {
        assertEq(kind.describe("clone", data(address(clone))), initDescription());
    }

    function testEmitJsonIsChecksummedTargetAndHexInitializeCall() external view {
        assertEq(
            kind.emitJson(data(address(clone))),
            string.concat(
                "\"target\":\"",
                vm.toString(address(clone)),
                "\",\"beacon\":\"",
                vm.toString(address(0)),
                "\",\"implementation\":\"",
                vm.toString(address(0)),
                "\",\"initializeCall\":\"",
                vm.toString(initializeCall()),
                "\""
            )
        );
    }

    function testPlanBeaconProxyInitUsesTheBeaconAtItsDeclaredImplementation() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.beacon = BEACON;
        d.implementation = IMPLEMENTATION;
        PlannedCall[] memory calls =
            kind.plan(ROOT, STATE_HASH, "clone", abi.encode(d), new bytes[](0), slotResult(bytes32(0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].uses, LibEdge.one(LibEdge.beaconImplementation(BEACON, IMPLEMENTATION)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.initialised(address(clone))));
        assertEq(calls[0].destroys.length, 0);
    }

    function testEmitJsonIncludesBeaconAndImplementation() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.beacon = BEACON;
        d.implementation = IMPLEMENTATION;
        assertEq(
            kind.emitJson(abi.encode(d)),
            string.concat(
                "\"target\":\"",
                vm.toString(address(clone)),
                "\",\"beacon\":\"",
                vm.toString(BEACON),
                "\",\"implementation\":\"",
                vm.toString(IMPLEMENTATION),
                "\",\"initializeCall\":\"",
                vm.toString(initializeCall()),
                "\""
            )
        );
    }
}
