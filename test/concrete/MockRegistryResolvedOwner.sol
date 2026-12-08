// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibConfigRegistry} from "../../src/lib/LibConfigRegistry.sol";

/// @title MockRegistryResolvedOwner
/// @notice Seats as `owner()` the address a config registry binding resolves to in its constructor.
contract MockRegistryResolvedOwner {
    address internal sOwner;

    /// @param authority The authority to resolve the name under.
    /// @param name The name to resolve.
    constructor(address authority, bytes32 name) {
        (bytes memory value,) = LibConfigRegistry.resolve(authority, name, keccak256("address"));
        sOwner = abi.decode(value, (address));
    }

    /// @return The resolved owner.
    function owner() external view returns (address) {
        return sOwner;
    }
}
