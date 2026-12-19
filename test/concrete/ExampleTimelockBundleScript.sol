// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle, TimelockBatch} from "../../src/lib/LibDeclaredStateBundle.sol";
import {LibPreStateCheckerDeploy} from "../../src/generated/LibPreStateCheckerDeploy.sol";
import {SafeTx} from "../../src/lib/LibSafeTx.sol";
import {ConventionDeclaredStateBundleScript} from "./ConventionDeclaredStateBundleScript.sol";

/// A `DeclaredStateBundleScript` over whatever resources and round the test
/// sets.
contract ExampleTimelockBundleScript is ConventionDeclaredStateBundleScript {
    string public constant BUNDLE_DIR = "fixture-lib/timelock-bundle-script";
    bytes32 public constant NAMESPACE = keccak256("example-timelock-bundle");

    string internal sRound = "round-1";

    constructor(Safe bundleSafe) ConventionDeclaredStateBundleScript(bundleSafe) {}

    function setRound(string memory roundName_) external {
        sRound = roundName_;
    }

    function roundName() public view returns (string memory) {
        return sRound;
    }

    function exposedStaleOperationsIn(TimelockBatch memory batch, VmSafe.EthGetLogs[] memory logs)
        external
        view
        returns (bytes32[] memory)
    {
        return staleOperationsIn(batch, logs);
    }

    /// `declaredBundle()` with stale operations selected from `logs` instead of
    /// the fork RPC's, which never holds logs emitted in a test.
    function declaredBundleTxsWithLogs(VmSafe.EthGetLogs[] memory logs) external returns (SafeTx[] memory) {
        DeclaredState memory state = declaredState();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(vm, state);
        TimelockBatch memory batch = timelockBatch(state, planned, LibDeclaredStateBundle.soleTimelock(planned));
        return LibDeclaredStateBundle.build(
            planned,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            state.rootSafe,
            migrationNamespace(),
            expectedStateHash(state),
            block.number,
            batch,
            staleOperationsIn(batch, logs)
        )
        .txs;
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
}
