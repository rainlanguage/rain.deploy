// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// @notice A migration script's record on its line: its id and the head it is
/// applied onto.
struct ScriptDeclaration {
    bytes32 id;
    bytes32 onto;
}

/// @notice Every migration `script/*.s.sol` implements this.
interface IMigrationScript {
    /// @param chainId The chain id.
    /// @return The script's declaration on `chainId`.
    function declaration(uint256 chainId) external pure returns (ScriptDeclaration memory);
}
