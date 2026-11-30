// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// @title MockImmutableBeaconBound
/// @notice Holds the beacon its constructor is given as an immutable, so its runtime code differs per beacon.
contract MockImmutableBeaconBound {
    /// The beacon.
    address public immutable iBeacon;

    /// @param beacon The beacon.
    //forge-lint: disable-next-line(missing-zero-check)
    constructor(address beacon) {
        iBeacon = beacon;
    }
}
