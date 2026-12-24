// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {DeclaredStatePlan} from "../../src/lib/LibDeclaredState.sol";
import {ConventionDeclaredStateBundleScript} from "./ConventionDeclaredStateBundleScript.sol";
import {SubgraphSourceVm} from "./SubgraphSourceVm.sol";

/// A `DeclaredStateBundleScript` over whatever resources, files and subgraph the test sets.
contract ExampleTimelockBundleScript is ConventionDeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/timelock-bundle-script";
    bytes32 public constant NAMESPACE = keccak256("example-timelock-bundle");

    string internal sPathName = "round-1";
    Vm internal sPlanVm;

    constructor(Safe bundleSafe) ConventionDeclaredStateBundleScript(bundleSafe) {}

    function setPathName(string memory pathName) external {
        sPathName = pathName;
    }

    function setSubgraph(string memory source) external {
        sPlanVm = Vm(address(new SubgraphSourceVm(source)));
    }

    function migrationNamespace() internal pure override returns (bytes32) {
        return NAMESPACE;
    }

    function bundleDir() internal pure override returns (string memory) {
        return BUNDLE_DIR;
    }

    /// A path per test keeps tests run in parallel off each other's files.
    function pathBase() internal view override returns (string memory) {
        return string.concat(bundleDir(), "/", vm.toString(block.chainid), "-", sPathName);
    }

    function planVm() internal view override returns (Vm) {
        if (address(sPlanVm) != address(0)) return sPlanVm;
        return super.planVm();
    }

    function exposedPlan() external view returns (DeclaredStatePlan memory) {
        return plan(planVm(), declaredState());
    }
}
