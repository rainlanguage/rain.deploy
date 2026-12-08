// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

struct PreStateCheck {
    address target;
    bytes data;
    bytes32 expectedReturnHash;
}

interface IPreStateChecker {
    error PreStateCallFailed(uint256 index, address target, bytes data, bytes result);
    error PreStateMismatch(uint256 index, address target, bytes data, bytes32 expected, bytes32 actual);

    function check(PreStateCheck[] calldata checks) external view;
}
