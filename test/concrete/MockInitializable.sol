// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Initializable} from "@openzeppelin-contracts-5.7.0/proxy/utils/Initializable.sol";

/// @title MockInitializable
/// @notice OpenZeppelin `Initializable` whose `value` is set once by `initialize`,
/// and whose initializers `disableInitializers` locks.
contract MockInitializable is Initializable {
    uint256 internal sValue;

    function initialize(uint256 initialValue) external initializer {
        sValue = initialValue;
    }

    function disableInitializers() external {
        _disableInitializers();
    }

    function value() external view returns (uint256) {
        return sValue;
    }
}
