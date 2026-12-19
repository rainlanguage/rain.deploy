// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {ConventionDeclaredStateBundleScript} from "./ConventionDeclaredStateBundleScript.sol";

/// A `DeclaredStateBundleScript` over whatever resources, known operations and
/// round the test sets.
contract ExampleTimelockBundleScript is ConventionDeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/timelock-bundle-script";
    bytes32 public constant NAMESPACE = keccak256("example-timelock-bundle");

    bytes32[] internal sKnownOperations;
    string internal sRound = "round-1";

    constructor(Safe bundleSafe) ConventionDeclaredStateBundleScript(bundleSafe) {}

    function setKnownOperations(bytes32[] memory operations) external {
        sKnownOperations = operations;
    }

    function setRound(string memory roundName_) external {
        sRound = roundName_;
    }

    function roundName() public view returns (string memory) {
        return sRound;
    }

    function migrationNamespace() internal pure override returns (bytes32) {
        return NAMESPACE;
    }

    function bundleDir() internal pure override returns (string memory) {
        return BUNDLE_DIR;
    }

    /// A round per test keeps tests run in parallel off each other's files.
    function round() internal pure override returns (string memory) {
        function() internal view returns (string memory) stored = roundName;
        function() internal pure returns (string memory) asPure;
        assembly ("memory-safe") {
            asPure := stored
        }
        return asPure();
    }

    function knownOperations() internal view override returns (bytes32[] memory) {
        return sKnownOperations;
    }
}
