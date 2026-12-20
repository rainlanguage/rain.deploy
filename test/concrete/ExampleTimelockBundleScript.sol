// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockBatch} from "../../src/lib/LibDeclaredStateBundle.sol";
import {ConventionDeclaredStateBundleScript} from "./ConventionDeclaredStateBundleScript.sol";

/// A `DeclaredStateBundleScript` over whatever resources, files and
/// `CallScheduled` logs the test sets.
contract ExampleTimelockBundleScript is ConventionDeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/timelock-bundle-script";
    bytes32 public constant NAMESPACE = keccak256("example-timelock-bundle");

    string internal sPathName = "round-1";
    bool internal sLogsSet;
    bytes internal sLogs;
    uint256 internal sLogsPageBlocks;

    constructor(Safe bundleSafe) ConventionDeclaredStateBundleScript(bundleSafe) {}

    function setPathName(string memory pathName) external {
        sPathName = pathName;
    }

    /// The fork RPC never holds logs emitted in a test.
    function setScheduledLogs(VmSafe.EthGetLogs[] memory logs) external {
        sLogsSet = true;
        sLogs = abi.encode(logs);
    }

    function setLogsPageBlocks(uint256 pageBlocks) external {
        sLogsPageBlocks = pageBlocks;
    }

    function exposedScheduledLogs(address timelock) external returns (VmSafe.EthGetLogs[] memory) {
        return scheduledLogs(timelock);
    }

    function exposedStaleOperationsIn(TimelockBatch memory batch, VmSafe.EthGetLogs[] memory logs)
        external
        view
        returns (bytes32[] memory)
    {
        return staleOperationsIn(batch, logs);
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

    function scheduledLogs(address timelock) internal override returns (VmSafe.EthGetLogs[] memory) {
        if (sLogsSet) return abi.decode(sLogs, (VmSafe.EthGetLogs[]));
        return super.scheduledLogs(timelock);
    }

    function logsPageBlocks() internal view override returns (uint256) {
        if (sLogsPageBlocks != 0) return sLogsPageBlocks;
        return super.logsPageBlocks();
    }
}
