// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Resource} from "../../src/interface/IResourceKind.sol";
import {DeclaredStateBundleScript} from "../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState} from "../../src/lib/LibDeclaredState.sol";

/// A `DeclaredStateBundleScript` over whatever resources the test sets.
contract ExampleDeclaredStateBundleScript is DeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/declared-state-bundle-script";
    string public constant ROUND = "round-1";
    bytes32 public constant NAMESPACE = keccak256("example-declared-state-bundle");

    Safe internal sSafe;
    address internal sChecker;
    bytes internal sResources;

    constructor(Safe bundleSafe, address checker) {
        sSafe = bundleSafe;
        sChecker = checker;
        sResources = abi.encode(new Resource[](0));
    }

    function setResources(Resource[] memory resources) external {
        sResources = abi.encode(resources);
    }

    function declaredState() internal view override returns (DeclaredState memory) {
        return DeclaredState({chainId: block.chainid, resources: abi.decode(sResources, (Resource[]))});
    }

    function rootSafe() internal view override returns (Safe) {
        return sSafe;
    }

    function preStateChecker() internal view override returns (address) {
        return sChecker;
    }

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
