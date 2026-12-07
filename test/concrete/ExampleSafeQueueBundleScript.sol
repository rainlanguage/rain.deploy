// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";

import {SafeBundleScript} from "../../src/abstract/SafeBundleScript.sol";
import {SafeQueueBundleScript} from "../../src/abstract/SafeQueueBundleScript.sol";
import {SafeTx} from "../../src/lib/LibSafeTx.sol";
import {MockCallRecorder} from "./MockCallRecorder.sol";

/// A one-call bundle into a call recorder that is authorable only once the
/// recorder holds exactly the one call a queued transaction makes.
contract ExampleSafeQueueBundleScript is SafeQueueBundleScript {
    /// `preflight` refuses: the queued call has not run.
    error QueuedCallMissing(uint256 callCount);
    /// `assertPostState` refuses.
    error PostStateMissing(uint256 callCount);

    Safe internal sSafe;
    MockCallRecorder internal sRecorder;
    string internal sArtifactPath;

    /// @param bundleSafe The Safe the bundle is for.
    /// @param recorder The call target.
    /// @param path Where `run()` writes the artifact.
    constructor(Safe bundleSafe, MockCallRecorder recorder, string memory path) {
        sSafe = bundleSafe;
        sRecorder = recorder;
        sArtifactPath = path;
    }

    /// The bundle's one transaction.
    /// @param recorder The call target.
    /// @return The transaction.
    function bundleCall(MockCallRecorder recorder) public pure returns (SafeTx memory) {
        return SafeTx({to: address(recorder), value: 0, data: "bundle", operation: Enum.Operation.Call});
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return sSafe;
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        uint256 callCount = sRecorder.callCount();
        if (callCount != 1) revert QueuedCallMissing(callCount);
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory) {
        SafeTx[] memory txs = new SafeTx[](1);
        txs[0] = bundleCall(sRecorder);
        return txs;
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        uint256 callCount = sRecorder.callCount();
        if (callCount != 2) revert PostStateMissing(callCount);
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view override returns (string memory) {
        return sArtifactPath;
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "Example queue bundle";
    }
}
