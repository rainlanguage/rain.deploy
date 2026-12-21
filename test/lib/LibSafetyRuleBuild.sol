// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {SafetyRule, SafetyRuleKind} from "../../src/interface/IResourceKind.sol";

library LibSafetyRuleBuild {
    function none() internal pure returns (SafetyRule[] memory) {
        return new SafetyRule[](0);
    }

    function only(SafetyRule memory rule) internal pure returns (SafetyRule[] memory) {
        SafetyRule[] memory rules = new SafetyRule[](1);
        rules[0] = rule;
        return rules;
    }

    function noDeployKey(address key) internal pure returns (SafetyRule memory) {
        address[] memory keys = new address[](1);
        keys[0] = key;
        return SafetyRule({kind: SafetyRuleKind.NoDeployKey, data: abi.encode(keys)});
    }

    function authorityIsSafe() internal pure returns (SafetyRule memory) {
        return SafetyRule({kind: SafetyRuleKind.AuthorityIsSafe, data: ""});
    }

    function minSafeThreshold(uint256 minimum) internal pure returns (SafetyRule memory) {
        return SafetyRule({kind: SafetyRuleKind.MinSafeThreshold, data: abi.encode(minimum)});
    }

    function minTimelockDelay(uint256 minimum) internal pure returns (SafetyRule memory) {
        return SafetyRule({kind: SafetyRuleKind.MinTimelockDelay, data: abi.encode(minimum)});
    }

    function timelockExecutorOpen() internal pure returns (SafetyRule memory) {
        return SafetyRule({kind: SafetyRuleKind.TimelockExecutorOpen, data: ""});
    }

    /// One of every rule kind, each set to fail any declaration it applies to
    /// that names `key` or a non-Safe authority.
    function everyKind(address key) internal pure returns (SafetyRule[] memory) {
        SafetyRule[] memory rules = new SafetyRule[](5);
        rules[0] = noDeployKey(key);
        rules[1] = authorityIsSafe();
        rules[2] = minSafeThreshold(type(uint256).max);
        rules[3] = minTimelockDelay(type(uint256).max);
        rules[4] = timelockExecutorOpen();
        return rules;
    }
}
