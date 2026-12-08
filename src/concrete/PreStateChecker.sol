// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {IPreStateChecker, PreStateCheck} from "../interface/IPreStateChecker.sol";

contract PreStateChecker is IPreStateChecker {
    function check(PreStateCheck[] calldata checks) external view {
        for (uint256 i = 0; i < checks.length; i++) {
            // slither-disable-next-line calls-loop
            (bool success, bytes memory result) = checks[i].target.staticcall(checks[i].data);
            if (!success) {
                revert PreStateCallFailed(i, checks[i].target, checks[i].data, result);
            }
            bytes32 actual = keccak256(result);
            if (actual != checks[i].expectedReturnHash) {
                revert PreStateMismatch(i, checks[i].target, checks[i].data, checks[i].expectedReturnHash, actual);
            }
        }
    }
}
