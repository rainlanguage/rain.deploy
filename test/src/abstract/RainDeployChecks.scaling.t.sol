// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {RainDeployChecksScalingHarness} from "../../concrete/RainDeployChecksScalingHarness.sol";

/// @title RainDeployChecksScalingTest
/// @notice Doubling the suites at most doubles, with slack, what each per-suite check costs, so no check grows with
/// the square of the suites or carries one suite's memory into the next.
contract RainDeployChecksScalingTest is Test {
    uint256 constant SUITES = 16;

    /// Twice the suites cost at most this many tenths of the gas.
    uint256 constant LINEAR_TENTHS = 23;

    function gasAt(uint256 count, function() external returns (uint256) measure) internal returns (uint256) {
        RainDeployChecksScalingHarness(measure.address).setCount(count);
        return measure();
    }

    function checkLinear(function() external returns (uint256) measure) internal {
        uint256 single = gasAt(SUITES, measure);
        uint256 double = gasAt(SUITES * 2, measure);
        assertLe(double * 10, single * LINEAR_TENTHS);
    }

    function testInternalConsistencyScalesLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.internalConsistencyGas);
    }

    function testEmbeddedDependenciesScaleLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.embeddedDependenciesGas);
    }

    function testDependencyRuntimeCodeScalesLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.dependencyRuntimeCodeGas);
    }
}
