// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract BeaconImplementationResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant BEACON_OWNER = address(0xB0);

    address internal constant TEXT_BEACON = 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed;
    address internal constant TEXT_IMPLEMENTATION = 0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359;
    bytes32 internal constant LEADING_ZERO_HASH = 0x000000000000000000000000000000000000000000000000000000000000c0de;

    BeaconImplementationResourceKind internal kind;
    UpgradeableBeacon internal beacon;
    address internal current;
    address internal declared;

    function setUp() public {
        kind = new BeaconImplementationResourceKind();
        current = address(new MockImplementation());
        declared = address(new MockImplementation());
        beacon = new UpgradeableBeacon(current, BEACON_OWNER);
    }

    function data(address beaconAddress, bytes32 beaconCodehash, address implementation)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(
            BeaconImplementationDeclaration({
                beacon: beaconAddress, beaconCodehash: beaconCodehash, implementation: implementation
            })
        );
    }

    /// Declares the code hash of the beacon `setUp` deploys.
    function data(address beaconAddress, address implementation) internal view returns (bytes memory) {
        return data(beaconAddress, address(beacon).codehash, implementation);
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource(
            "vault-beacon",
            BeaconImplementationDeclaration({
                beacon: address(beacon), beaconCodehash: address(beacon).codehash, implementation: declared
            })
        );
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault-beacon");
        assertEq(resource.data, data(address(beacon), declared));
    }

    function testNameIsBeaconImplementation() external view {
        assertEq(kind.name(), "beacon-implementation");
    }

    function planObserved(string memory label, bytes memory declaration) internal view returns (PlannedCall[] memory) {
        return kind.plan(
            ROOT_SAFE,
            STATE_HASH,
            label,
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
    }

    function testObserveIsOneImplementationReadOnBeacon() external view {
        Observation[] memory observations = kind.observe(data(address(beacon), declared));
        assertEq(observations.length, 1);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].target, address(beacon));
        assertEq(observations[0].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
    }

    function testPlanRevertingImplementationReadRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declaration = data(address(reverting), declared);
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(UpgradeableBeacon.implementation, ()),
                hex"c0ffee"
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "vault-beacon", declaration, new bytes[](0), results);
    }

    function testPlanObservationRevertedCarriesThePassedResult(
        address resultTarget,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: resultTarget,
            data: resultData,
            success: false,
            returnData: returnData
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, resultTarget, resultData, returnData)
        );
        kind.plan(ROOT_SAFE, STATE_HASH, "vault-beacon", data(address(beacon), declared), new bytes[](0), results);
    }

    function testPlanMatchedImplementationPlansNoCalls() external view {
        assertEq(planObserved("vault-beacon", data(address(beacon), current)).length, 0);
    }

    function testPlanDriftedImplementationPlansOneUpgrade() external view {
        PlannedCall[] memory calls = planObserved("vault-beacon", data(address(beacon), declared));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(beacon));
        assertEq(calls[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declared)));
        assertEq(
            calls[0].description,
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(beacon), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.beaconImplementation(address(beacon), declared)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.beaconImplementation(address(beacon), current)));
    }

    function testPlannedUpgradeConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved("vault-beacon", data(address(beacon), declared));
        vm.prank(BEACON_OWNER);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(beacon.implementation(), declared);
        assertEq(planObserved("vault-beacon", data(address(beacon), declared)).length, 0);
    }

    function testDescribeIsUpgradeDescription() external view {
        assertEq(
            kind.describe("vault-beacon", data(address(beacon), declared)),
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
    }

    function testCheckRefusesZeroBeacon() external view {
        assertEq(kind.check(data(address(0), declared)), "zero beacon");
    }

    function testCheckRefusesZeroImplementation() external view {
        assertEq(kind.check(data(address(beacon), address(0))), "zero implementation");
    }

    function testCheckRefusesZeroBeaconBeforeZeroImplementation() external view {
        assertEq(kind.check(data(address(0), address(0))), "zero beacon");
    }

    function testCheckAcceptsImplementationWithCode() external view {
        assertEq(kind.check(data(address(beacon), declared)), "");
    }

    function testCheckAcceptsImplementationWithAnyCode(bytes memory code) external {
        vm.assume(code.length > 0);
        // EIP-3541: no deployed code starts with 0xEF, and vm.etch refuses an 0xEF01 prefix.
        vm.assume(code[0] != 0xEF);
        address implementation = makeAddr("implementation");
        vm.etch(implementation, code);
        assertEq(kind.check(data(address(beacon), implementation)), "");
    }

    function testCheckImplementationWithoutCodeRaisesImplementationNotDeployed(
        address beaconAddress,
        address implementation,
        uint256 balance
    ) external {
        assumeNotPrecompile(beaconAddress);
        assumeNotForgeAddress(beaconAddress);
        vm.assume(beaconAddress != address(0));
        vm.assume(beaconAddress != address(kind));
        vm.assume(beaconAddress != address(this));
        vm.assume(implementation != address(0));
        vm.assume(implementation != beaconAddress);
        vm.assume(implementation.code.length == 0);
        vm.etch(beaconAddress, address(beacon).code);
        vm.deal(implementation, balance);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.ImplementationNotDeployed.selector, beaconAddress, implementation
            )
        );
        kind.check(data(beaconAddress, implementation));
    }

    function testCheckRefusesZeroBeaconCodehash() external view {
        assertEq(kind.check(data(address(beacon), bytes32(0), declared)), "zero beacon codehash");
    }

    function testCheckRefusesZeroBeaconBeforeZeroBeaconCodehash() external view {
        assertEq(kind.check(data(address(0), bytes32(0), declared)), "zero beacon");
        assertEq(kind.check(data(address(0), bytes32(0), address(0))), "zero beacon");
    }

    function testCheckRefusesZeroBeaconCodehashBeforeZeroImplementation() external view {
        assertEq(kind.check(data(address(beacon), bytes32(0), address(0))), "zero beacon codehash");
    }

    function testCheckDeclarationRefusalsReturnBeforeLiveBeaconChecks() external {
        address undeployed = makeAddr("undeployed beacon");
        assertEq(kind.check(data(undeployed, bytes32(0), declared)), "zero beacon codehash");
        assertEq(kind.check(data(undeployed, address(0))), "zero implementation");
        assertEq(kind.check(data(address(beacon), keccak256(address(kind).code), address(0))), "zero implementation");
    }

    function testCheckBeaconWithoutCodeRaisesBeaconNotDeployed(
        address beaconAddress,
        bytes32 beaconCodehash,
        uint256 balance
    ) external {
        vm.assume(beaconAddress != address(0));
        vm.assume(beaconAddress.code.length == 0);
        vm.assume(beaconCodehash != bytes32(0));
        vm.deal(beaconAddress, balance);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplementationResourceKind.BeaconNotDeployed.selector, beaconAddress)
        );
        kind.check(data(beaconAddress, beaconCodehash, declared));
    }

    function testCheckFundedAccountDeclaredAtEmptyCodeHashRaisesBeaconNotDeployed() external {
        address account = makeAddr("funded");
        vm.deal(account, 1);
        assertEq(account.codehash, keccak256(""));
        vm.expectRevert(abi.encodeWithSelector(BeaconImplementationResourceKind.BeaconNotDeployed.selector, account));
        kind.check(data(account, keccak256(""), declared));
    }

    function testCheckBeaconWithCodeRemovedRaisesBeaconNotDeployed() external {
        bytes memory declaration = data(address(beacon), declared);
        assertEq(kind.check(declaration), "");
        vm.etch(address(beacon), "");
        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplementationResourceKind.BeaconNotDeployed.selector, address(beacon))
        );
        kind.check(declaration);
    }

    function testCheckAcceptsCodehashOfTheDeployedBeaconCode() external view {
        assertEq(kind.check(data(address(beacon), keccak256(address(beacon).code), declared)), "");
    }

    function testCheckWrongBeaconCodehashRaisesBeaconCodehashMismatch(bytes32 wrong) external {
        bytes32 actual = keccak256(address(beacon).code);
        vm.assume(wrong != bytes32(0));
        vm.assume(wrong != actual);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.BeaconCodehashMismatch.selector, address(beacon), wrong, actual
            )
        );
        kind.check(data(address(beacon), wrong, declared));
    }

    function testCheckBeaconWithCodeReplacedRaisesBeaconCodehashMismatch() external {
        bytes memory declaration = data(address(beacon), declared);
        bytes32 original = keccak256(address(beacon).code);
        bytes memory replacement = address(kind).code;
        assertEq(kind.check(declaration), "");
        vm.etch(address(beacon), replacement);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.BeaconCodehashMismatch.selector,
                address(beacon),
                original,
                keccak256(replacement)
            )
        );
        kind.check(declaration);
    }

    function testCheckLiveOrderIsBeaconNotDeployedThenCodehashMismatchThenImplementationNotDeployed() external {
        address beaconAddress = makeAddr("beacon");
        address implementation = makeAddr("implementation");
        bytes memory beaconCode = address(beacon).code;
        bytes32 beaconHash = keccak256(beaconCode);
        bytes32 otherHash = keccak256(address(kind).code);

        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplementationResourceKind.BeaconNotDeployed.selector, beaconAddress)
        );
        kind.check(data(beaconAddress, otherHash, implementation));

        vm.etch(beaconAddress, beaconCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.BeaconCodehashMismatch.selector, beaconAddress, otherHash, beaconHash
            )
        );
        kind.check(data(beaconAddress, otherHash, implementation));

        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.ImplementationNotDeployed.selector, beaconAddress, implementation
            )
        );
        kind.check(data(beaconAddress, beaconHash, implementation));

        vm.etch(implementation, declared.code);
        assertEq(kind.check(data(beaconAddress, beaconHash, implementation)), "");
    }

    function testEmitJsonIsChecksummedBeaconThenPaddedBeaconCodehashThenChecksummedImplementation() external view {
        assertEq(
            kind.emitJson(data(TEXT_BEACON, LEADING_ZERO_HASH, TEXT_IMPLEMENTATION)),
            "\"beacon\":\"0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\",\"beaconCodehash\":\"0x000000000000000000000000000000000000000000000000000000000000c0de\",\"implementation\":\"0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359\""
        );
    }

    function testCheckImplementationWithCodeRemovedRaisesImplementationNotDeployed() external {
        assertEq(kind.check(data(address(beacon), declared)), "");
        vm.etch(declared, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.ImplementationNotDeployed.selector, address(beacon), declared
            )
        );
        kind.check(data(address(beacon), declared));
    }

    function testCheckRefusesZeroBeaconBeforeImplementationWithoutCode() external {
        assertEq(kind.check(data(address(0), makeAddr("no code"))), "zero beacon");
    }
}
