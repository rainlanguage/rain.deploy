// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// Identified through ERC-165 so callers never decode a kind's data themselves.
interface ITimelockResourceKind {
    /// False when `data` declares a different timelock.
    function declaredExecutors(bytes memory data, address timelock) external pure returns (bool, address[] memory);
}
