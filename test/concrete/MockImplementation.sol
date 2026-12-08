// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// @title MockImplementation
/// @notice Any contract with code, for a beacon to point at.
contract MockImplementation {
    function version() external pure returns (uint256) {
        return 1;
    }
}
