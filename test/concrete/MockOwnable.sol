// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";

/// @title MockOwnable
/// @notice OpenZeppelin `Ownable` with nothing added.
contract MockOwnable is Ownable {
    constructor(address initialOwner) Ownable(initialOwner) {}
}
