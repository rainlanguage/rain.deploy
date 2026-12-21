// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Clones} from "@openzeppelin-contracts-5.7.0/proxy/Clones.sol";
import {
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SafetyRule
} from "../../../../src/interface/IResourceKind.sol";
import {
    DeclaredState,
    DeclaredStatePlan,
    LibDeclaredState,
    ReleasedRecordRef
} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibSafetyRuleBuild} from "../../../lib/LibSafetyRuleBuild.sol";
import {
    CloneInitialisationDeclaration,
    CloneInitialisationResourceKind,
    INITIALIZABLE_STORAGE
} from "../../../../src/concrete/kind/CloneInitialisationResourceKind.sol";
import {MockInitializable} from "../../../concrete/MockInitializable.sol";

contract CloneInitialisationResourceKindTest is Test {
    uint256 internal constant VALUE = 7;
    address internal constant ROOT = address(0xA0);
    address internal constant BEACON = address(0xBE);
    address internal constant IMPLEMENTATION = address(0x1A);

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

    function planObserved(bytes memory encoded) internal view returns (PlannedCall[] memory) {
        return kind.plan(ROOT, "clone", encoded, LibDeclaredState.observe(vm, kind.observe(encoded)));
    }

    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, state);
    }

    function slotResult(bytes32 word) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            form: ObservationForm.StorageRead,
            target: address(clone),
            data: abi.encode(INITIALIZABLE_STORAGE),
            success: true,
            returnData: abi.encode(word)
        });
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

    function testObserveIsAStorageReadOfTheInitializableSlot() external view {
        Observation[] memory observations = kind.observe(data(address(clone)));
        assertEq(observations.length, 1);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StorageRead));
        assertEq(observations[0].target, address(clone));
        assertEq(observations[0].data, abi.encode(INITIALIZABLE_STORAGE));
    }

    function testObservingAnUninitialisedCloneReadsZeroAndWritesNothing() external {
        Observation[] memory observations = kind.observe(data(address(clone)));
        vm.record();
        vm.expectCall(address(clone), "", 0);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, observations);
        (, bytes32[] memory writes) = vm.accesses(address(clone));
        assertEq(writes.length, 0);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(bytes32(0)));
    }

    function testObservingAnInitialisedCloneReadsVersionOne() external {
        clone.initialize(VALUE);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(data(address(clone))));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(bytes32(uint256(1))));
    }

    function testCheckRefusesZeroTarget() external view {
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), data(address(0))), "zero target");
    }

    function testCheckRefusesInitializeCallShorterThanASelector() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbcc";
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), abi.encode(d)), "no initialize call");
    }

    function testCheckReasonOrderIsTargetThenInitialize() external view {
        CloneInitialisationDeclaration memory d = declaration(address(0));
        d.initializeCall = "";
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), abi.encode(d)), "zero target");
        d.target = address(clone);
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), abi.encode(d)), "no initialize call");
    }

    function testCheckAcceptsFourByteCall() external view {
        CloneInitialisationDeclaration memory d = declaration(address(clone));
        d.initializeCall = hex"aabbccdd";
        assertEq(kind.check(new SafetyRule[](0), new Resource[](0), abi.encode(d)), "");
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
        assertEq(kind.plan(ROOT, "clone", data(address(clone)), slotResult(word)).length, 0);
    }

    function testPlanZeroInitializedVersionInitialisesWhateverTheHighBits(uint192 high) external view {
        bytes32 word = bytes32(uint256(high) << 64);
        assertInitCall(kind.plan(ROOT, "clone", data(address(clone)), slotResult(word)));
    }

    function testPlanDisabledInitializersPlansNoCalls() external {
        clone.disableInitializers();
        assertEq(planObserved(data(address(clone))).length, 0);
    }

    function testPlanAddsNoGuardCheckForCloneInitialisation() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("clone", declaration(address(clone)));
        DeclaredStatePlan memory planned = this.externalPlan(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: resources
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
        PlannedCall[] memory calls = kind.plan(ROOT, "clone", abi.encode(d), slotResult(bytes32(0)));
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

    function testCheckIgnoresEverySafetyRule() external view {
        assertEq(kind.check(LibSafetyRuleBuild.everyKind(address(clone)), new Resource[](0), data(address(clone))), "");
    }
}
