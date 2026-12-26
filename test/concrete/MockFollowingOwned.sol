// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// Its owner or its leader moves it.
contract MockFollowingOwned {
    address public owner;
    address public leader;

    //forge-lint: disable-next-line(missing-zero-check)
    constructor(address initialOwner) {
        owner = initialOwner;
    }

    //forge-lint: disable-next-line(missing-zero-check)
    function follow(address newLeader) external {
        leader = newLeader;
    }

    //forge-lint: disable-next-line(missing-zero-check)
    function transferOwnership(address newOwner) external {
        require(msg.sender == owner || msg.sender == leader, "not owner or leader");
        owner = newOwner;
    }
}
