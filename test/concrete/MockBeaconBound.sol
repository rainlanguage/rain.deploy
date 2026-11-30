// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// @title MockBeaconBound
/// @notice Holds the beacon its constructor is given in storage, so its runtime code is the same whichever beacon.
contract MockBeaconBound {
    /// The beacon.
    address public sBeacon;

    /// @param beacon The beacon.
    //forge-lint: disable-next-line(missing-zero-check)
    constructor(address beacon) {
        sBeacon = beacon;
    }
}
