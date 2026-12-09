// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationResult} from "../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract LibDeclaredStateObserveTest is Test {
    function externalObserve(Observation[] memory observations) external view returns (ObservationResult[] memory) {
        return LibDeclaredState.observe(observations);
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
        observations[0] = Observation({target: address(reverting), data: hex"01"});
        observations[1] = Observation({target: address(returning), data: hex"02"});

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
        observations[0] = Observation({target: address(reverting), data: hex"01"});
        ObservationResult[] memory results = this.externalObserve(observations);
        assertFalse(results[0].success);
        assertEq(results[0].returnData, "");
    }

    function testObserveSendsTheObservationCalldata(bytes memory data) external {
        MockScriptedAnswer target = new MockScriptedAnswer();
        // forge-lint: disable-next-line(unsafe-typecast)
        vm.assume(data.length < 4 || bytes4(data) != MockScriptedAnswer.setAnswer.selector);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({target: address(target), data: data});
        vm.expectCall(address(target), data);
        this.externalObserve(observations);
    }
}
