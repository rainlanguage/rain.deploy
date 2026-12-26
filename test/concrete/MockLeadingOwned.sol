// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MockFollowingOwned} from "./MockFollowingOwned.sol";

/// A transfer moves the follower with it, so the owner's own transfer of the follower then fails.
contract MockLeadingOwned {
    address public owner;
    MockFollowingOwned internal immutable FOLLOWER;

    //forge-lint: disable-next-line(missing-zero-check)
    constructor(address initialOwner, MockFollowingOwned follower) {
        owner = initialOwner;
        FOLLOWER = follower;
    }

    //forge-lint: disable-next-line(missing-zero-check)
    function transferOwnership(address newOwner) external {
        require(msg.sender == owner, "not owner");
        owner = newOwner;
        FOLLOWER.transferOwnership(newOwner);
    }
}
