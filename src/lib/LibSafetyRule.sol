// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {SafetyRule, SafetyRuleKind} from "../interface/IResourceKind.sol";

/// One checker per rule kind. Each returns "" when the rule holds or does not
/// apply, else the reason.
library LibSafetyRule {
    /// `NoDeployKey` data: `abi.encode(address[] deployKeys)`.
    function checkNoDeployKey(SafetyRule[] memory rules, address[] memory authorities)
        internal
        pure
        returns (string memory)
    {
        for (uint256 r = 0; r < rules.length; r++) {
            if (rules[r].kind != SafetyRuleKind.NoDeployKey) continue;
            address[] memory keys = abi.decode(rules[r].data, (address[]));
            for (uint256 i = 0; i < authorities.length; i++) {
                for (uint256 k = 0; k < keys.length; k++) {
                    if (authorities[i] == keys[k]) return "deploy key holds authority";
                }
            }
        }
        return "";
    }

    /// `AuthorityIsSafe` data: empty. An authority is a Safe when it has code
    /// and answers `getThreshold`.
    function checkAuthorityIsSafe(SafetyRule[] memory rules, address[] memory authorities)
        internal
        view
        returns (string memory)
    {
        for (uint256 r = 0; r < rules.length; r++) {
            if (rules[r].kind != SafetyRuleKind.AuthorityIsSafe) continue;
            for (uint256 i = 0; i < authorities.length; i++) {
                if (authorities[i].code.length == 0) return "authority is not a Safe";
                // slither-disable-next-line calls-loop,low-level-calls
                (bool success, bytes memory returnData) =
                    authorities[i].staticcall(abi.encodeCall(OwnerManager.getThreshold, ()));
                if (!success || returnData.length != 32) return "authority is not a Safe";
            }
        }
        return "";
    }

    /// `MinSafeThreshold` data: `abi.encode(uint256 minimum)`.
    function checkMinSafeThreshold(SafetyRule[] memory rules, uint256 threshold) internal pure returns (string memory) {
        for (uint256 r = 0; r < rules.length; r++) {
            if (rules[r].kind != SafetyRuleKind.MinSafeThreshold) continue;
            if (threshold < abi.decode(rules[r].data, (uint256))) return "Safe threshold below minimum";
        }
        return "";
    }

    /// `MinTimelockDelay` data: `abi.encode(uint256 minimum)`.
    function checkMinTimelockDelay(SafetyRule[] memory rules, uint256 minDelay) internal pure returns (string memory) {
        for (uint256 r = 0; r < rules.length; r++) {
            if (rules[r].kind != SafetyRuleKind.MinTimelockDelay) continue;
            if (minDelay < abi.decode(rules[r].data, (uint256))) return "timelock minDelay below minimum";
        }
        return "";
    }

    /// `TimelockExecutorOpen` data: empty.
    function checkTimelockExecutorOpen(SafetyRule[] memory rules, address[] memory executors)
        internal
        pure
        returns (string memory)
    {
        for (uint256 r = 0; r < rules.length; r++) {
            if (rules[r].kind != SafetyRuleKind.TimelockExecutorOpen) continue;
            bool open = false;
            for (uint256 i = 0; i < executors.length; i++) {
                if (executors[i] == address(0)) open = true;
            }
            if (!open) return "executor not open";
        }
        return "";
    }

    function name(SafetyRuleKind kind) internal pure returns (string memory) {
        if (kind == SafetyRuleKind.NoDeployKey) return "NoDeployKey";
        if (kind == SafetyRuleKind.AuthorityIsSafe) return "AuthorityIsSafe";
        if (kind == SafetyRuleKind.MinSafeThreshold) return "MinSafeThreshold";
        if (kind == SafetyRuleKind.MinTimelockDelay) return "MinTimelockDelay";
        return "TimelockExecutorOpen";
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory accounts = new address[](1);
        accounts[0] = account;
        return accounts;
    }
}
