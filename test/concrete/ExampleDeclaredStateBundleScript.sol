// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {ConventionDeclaredStateBundleScript} from "./ConventionDeclaredStateBundleScript.sol";

/// A `DeclaredStateBundleScript` over whatever resources the test sets, writing
/// under a test fixture dir in its own namespace.
contract ExampleDeclaredStateBundleScript is ConventionDeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/declared-state-bundle-script";
    string public constant ROUND = "round-1";
    bytes32 public constant NAMESPACE = keccak256("example-declared-state-bundle");

    constructor(Safe bundleSafe) ConventionDeclaredStateBundleScript(bundleSafe) {}

    function migrationNamespace() internal pure override returns (bytes32) {
        return NAMESPACE;
    }

    function bundleDir() internal pure override returns (string memory) {
        return BUNDLE_DIR;
    }

    function round() internal pure override returns (string memory) {
        return ROUND;
    }
}
