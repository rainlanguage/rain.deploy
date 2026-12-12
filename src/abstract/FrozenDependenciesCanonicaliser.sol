// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {CommonBase} from "forge-std-1.17.0/src/Base.sol";
import {LibRainDeploySnapshot} from "../lib/LibRainDeploySnapshot.sol";

/// Runs `LibRainDeploySnapshot.canonicaliseFrozenDependencies` in its own call
/// frame so the records it reads are discarded on return.
contract FrozenDependenciesCanonicaliser is CommonBase {
    function canonicalise(string memory root, string[] memory networks) external {
        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, root, networks);
    }
}
