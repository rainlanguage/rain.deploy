// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {ExpectedCall, Observation, ObservationForm, ObservationResult} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract LibDeclaredStateObserveTest is Test {
    bytes internal constant CALLDATA_ECHO_CODE = hex"366000600037366000f3";

    function externalObserve(Observation[] memory observations) external view returns (ObservationResult[] memory) {
        return LibDeclaredState.observe(vm, new DataSource[](0), observations);
    }

    function testObserveNoObservationsIsNoResults() external view {
        assertEq(this.externalObserve(new Observation[](0)).length, 0);
    }

    function testObserveRecordsReturnsAndRevertsInOrder() external {
        MockScriptedAnswer returning = new MockScriptedAnswer();
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        returning.setAnswer(false, hex"aabb");
        reverting.setAnswer(true, hex"ccdd");
        Observation[] memory observations = new Observation[](2);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(reverting), data: hex"01"});
        observations[1] = Observation({form: ObservationForm.StaticCall, target: address(returning), data: hex"02"});

        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(results.length, 2);
        assertEq(results[0].target, address(reverting));
        assertEq(results[0].data, hex"01");
        assertFalse(results[0].success);
        assertEq(results[0].returnData, hex"ccdd");
        assertEq(results[1].target, address(returning));
        assertEq(results[1].data, hex"02");
        assertTrue(results[1].success);
        assertEq(results[1].returnData, hex"aabb");
    }

    function testObserveRecordsEmptyRevert() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, "");
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(reverting), data: hex"01"});
        ObservationResult[] memory results = this.externalObserve(observations);
        assertFalse(results[0].success);
        assertEq(results[0].returnData, "");
    }

    function testObserveSendsTheObservationCalldata(bytes memory data) external {
        MockScriptedAnswer target = new MockScriptedAnswer();
        // forge-lint: disable-next-line(unsafe-typecast)
        vm.assume(data.length < 4 || bytes4(data) != MockScriptedAnswer.setAnswer.selector);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(target), data: data});
        vm.expectCall(address(target), data);
        this.externalObserve(observations);
    }

    function testObserveStaticCallRecordsItsForm() external {
        MockScriptedAnswer target = new MockScriptedAnswer();
        target.setAnswer(false, hex"aa");
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(target), data: hex"01"});
        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(uint256(results[0].form), uint256(ObservationForm.StaticCall));
    }

    function testObserveStorageReadLoadsTheSlot(bytes32 slot, bytes32 value) external {
        address target = address(new MockScriptedAnswer());
        vm.store(target, slot, value);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({form: ObservationForm.StorageRead, target: target, data: abi.encode(slot)});

        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(results.length, 1);
        assertEq(uint256(results[0].form), uint256(ObservationForm.StorageRead));
        assertEq(results[0].target, target);
        assertEq(results[0].data, abi.encode(slot));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(value));
    }

    function testObserveStorageReadOfUnwrittenSlotIsZero(bytes32 slot) external {
        MockScriptedAnswer target = new MockScriptedAnswer();
        Observation[] memory observations = new Observation[](1);
        observations[0] =
            Observation({form: ObservationForm.StorageRead, target: address(target), data: abi.encode(slot)});
        ObservationResult[] memory results = this.externalObserve(observations);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(bytes32(0)));
    }

    function testObserveStorageReadMakesNoCall() external {
        MockScriptedAnswer target = new MockScriptedAnswer();
        target.setAnswer(true, hex"c0ffee");
        Observation[] memory observations = new Observation[](1);
        observations[0] =
            Observation({form: ObservationForm.StorageRead, target: address(target), data: abi.encode(bytes32(0))});
        vm.expectCall(address(target), "", 0);
        ObservationResult[] memory results = this.externalObserve(observations);
        assertTrue(results[0].success);
    }

    function testObserveMixedFormsKeepTheirOrder() external {
        MockScriptedAnswer called = new MockScriptedAnswer();
        called.setAnswer(true, hex"bb");
        MockScriptedAnswer read = new MockScriptedAnswer();
        bytes32 slot = keccak256("slot");
        vm.store(address(read), slot, bytes32(uint256(0x1234)));
        Observation[] memory observations = new Observation[](3);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: address(called), data: hex"01"});
        observations[1] =
            Observation({form: ObservationForm.StorageRead, target: address(read), data: abi.encode(slot)});
        observations[2] = Observation({form: ObservationForm.StaticCall, target: address(called), data: hex"03"});

        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(results.length, 3);
        assertEq(uint256(results[0].form), uint256(ObservationForm.StaticCall));
        assertFalse(results[0].success);
        assertEq(results[0].returnData, hex"bb");
        assertEq(uint256(results[1].form), uint256(ObservationForm.StorageRead));
        assertEq(results[1].target, address(read));
        assertTrue(results[1].success);
        assertEq(results[1].returnData, abi.encode(bytes32(uint256(0x1234))));
        assertEq(uint256(results[2].form), uint256(ObservationForm.StaticCall));
        assertEq(results[2].data, hex"03");
        assertFalse(results[2].success);
    }

    function testObserveExpectationSendsTheStatedCallNotTheEncodedExpectation(bytes memory data, bytes memory answer)
        external
    {
        address target = makeAddr("calldata echo");
        vm.etch(target, CALLDATA_ECHO_CODE);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.Expectation,
            target: target,
            data: abi.encode(ExpectedCall({data: data, answer: answer}))
        });

        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(results.length, 1);
        assertTrue(results[0].success);
        assertEq(results[0].returnData, data);
    }

    function testObserveExpectationRecordsReturnsAndReverts() external {
        MockScriptedAnswer returning = new MockScriptedAnswer();
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        returning.setAnswer(false, hex"aabb");
        reverting.setAnswer(true, hex"ccdd");
        bytes memory answeredByRevert = abi.encode(ExpectedCall({data: hex"01", answer: hex"ccdd"}));
        bytes memory unmet = abi.encode(ExpectedCall({data: hex"02", answer: hex"ee"}));
        bytes memory met = abi.encode(ExpectedCall({data: hex"03", answer: hex"aabb"}));
        Observation[] memory observations = new Observation[](3);
        observations[0] =
            Observation({form: ObservationForm.Expectation, target: address(reverting), data: answeredByRevert});
        observations[1] = Observation({form: ObservationForm.Expectation, target: address(returning), data: unmet});
        observations[2] = Observation({form: ObservationForm.Expectation, target: address(returning), data: met});

        ObservationResult[] memory results = this.externalObserve(observations);
        assertEq(results.length, 3);
        assertEq(uint256(results[0].form), uint256(ObservationForm.Expectation));
        assertEq(results[0].target, address(reverting));
        assertEq(results[0].data, answeredByRevert);
        assertFalse(results[0].success);
        assertEq(results[0].returnData, hex"ccdd");
        assertEq(uint256(results[1].form), uint256(ObservationForm.Expectation));
        assertEq(results[1].target, address(returning));
        assertEq(results[1].data, unmet);
        assertTrue(results[1].success);
        assertEq(results[1].returnData, hex"aabb");
        assertEq(uint256(results[2].form), uint256(ObservationForm.Expectation));
        assertEq(results[2].target, address(returning));
        assertEq(results[2].data, met);
        assertTrue(results[2].success);
        assertEq(results[2].returnData, hex"aabb");
    }
}
