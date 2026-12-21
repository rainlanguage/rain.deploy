// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {AccessControl} from "@openzeppelin-contracts-5.7.0/access/AccessControl.sol";

/// @title MockAccessControl
/// @notice OpenZeppelin `AccessControl` with `admin` holding the default admin
/// role, and an open `setRoleAdmin`.
contract MockAccessControl is AccessControl {
    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }

    function setRoleAdmin(bytes32 role, bytes32 adminRole) external {
        _setRoleAdmin(role, adminRole);
    }
}
