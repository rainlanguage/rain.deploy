// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// @title MockBoundOwner
/// @notice Answers `owner()` with the address its constructor is given.
contract MockBoundOwner {
    /// The owner.
    address public sOwner;

    /// @param owner_ The owner.
    //forge-lint: disable-next-line(missing-zero-check)
    constructor(address owner_) {
        sOwner = owner_;
    }

    /// @return The owner.
    function owner() external view returns (address) {
        return sOwner;
    }
}
