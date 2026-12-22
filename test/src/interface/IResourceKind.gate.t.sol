// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

contract IResourceKindGateTest is Test {
    function testPlannedCallsMockKindGateIsZeroForAnyData(bytes memory anyData) external {
        assertEq(new MockPlannedCallsResourceKind().gate(anyData), address(0));
    }

    function testObservationEchoMockKindGateIsZeroForAnyData(bytes memory anyData) external {
        assertEq(new MockObservationEchoResourceKind().gate(anyData), address(0));
    }
}
