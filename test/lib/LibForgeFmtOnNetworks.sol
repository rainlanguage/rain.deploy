// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";

/// @title LibForgeFmtOnNetworks
/// @notice The released lib's `onNetworks` dependencies line as `forge fmt` wraps it, so emitter output compares
/// byte-exactly to the committed file. Every committed record prefix puts that line past the 120-column limit.
library LibForgeFmtOnNetworks {
    /// @param vm The Vm.
    /// @param emitted The emitter's output.
    /// @return `emitted` with every `onNetworks` dependencies line wrapped as `forge fmt` writes it.
    function wrapped(Vm vm, string memory emitted) internal pure returns (string memory) {
        return vm.replace(
            vm.replace(
                emitted,
                "dependencies: LibRainDeploy.onNetworks(abi.decode(",
                "dependencies: LibRainDeploy.onNetworks(\n                abi.decode("
            ),
            "(DeployDependency[])), networks),\n",
            "(DeployDependency[])), networks\n            ),\n"
        );
    }
}
