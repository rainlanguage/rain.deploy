// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";

/// @title MockOwnableWhileOtherOwnedBy
/// @notice OpenZeppelin `Ownable` whose ownership moves only while `OTHER` is
/// owned by `OTHER_OWNER`.
contract MockOwnableWhileOtherOwnedBy is Ownable {
    error OtherOwnedBy(address held);
    error ZeroOtherOwner();

    Ownable public immutable OTHER;
    address public immutable OTHER_OWNER;

    constructor(address initialOwner, Ownable other, address otherOwner) Ownable(initialOwner) {
        if (otherOwner == address(0)) revert ZeroOtherOwner();
        OTHER = other;
        OTHER_OWNER = otherOwner;
    }

    function transferOwnership(address newOwner) public override {
        address held = OTHER.owner();
        if (held != OTHER_OWNER) revert OtherOwnedBy(held);
        super.transferOwnership(newOwner);
    }
}
