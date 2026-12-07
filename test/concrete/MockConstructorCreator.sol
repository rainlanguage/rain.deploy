// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MockDeployable} from "./MockDeployable.sol";

/// @title MockConstructorCreator
/// @notice CREATEs a `MockDeployable` in its constructor, so a second deploy at its address collides.
contract MockConstructorCreator {
    /// The contract its constructor created.
    MockDeployable public sCreated;

    constructor() {
        sCreated = new MockDeployable();
    }
}
