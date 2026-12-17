// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";

import {ExampleSafeBundleScript} from "./ExampleSafeBundleScript.sol";
import {MockCallRecorder} from "./MockCallRecorder.sol";

/// `ExampleSafeBundleScript` with per-transaction descriptions and a record,
/// both carrying the recorder's call count when they are read.
contract RecordingExampleSafeBundleScript is ExampleSafeBundleScript {
    string internal sRecordPath;

    /// @param bundleSafe The Safe the bundle is for.
    /// @param recorder The call target.
    /// @param path Where `run()` writes the artifact.
    /// @param record Where `run()` writes the record.
    constructor(Safe bundleSafe, MockCallRecorder recorder, string memory path, string memory record)
        ExampleSafeBundleScript(bundleSafe, recorder, path)
    {
        sRecordPath = record;
    }

    function bundleDescriptions() internal view override returns (string[] memory) {
        string[] memory descriptions = new string[](sFirstCallOnly ? 1 : 2);
        descriptions[0] = string.concat("first after ", vm.toString(sRecorder.callCount()), " calls");
        if (!sFirstCallOnly) descriptions[1] = "second \"quoted\"";
        return descriptions;
    }

    function recordPath() internal view override returns (string memory) {
        return sRecordPath;
    }

    function bundleRecord(bytes32 bundleSafeTxHash, uint256 nonce) internal view override returns (string memory) {
        return string.concat(
            "{\"hash\":\"",
            vm.toString(bundleSafeTxHash),
            "\",\"nonce\":",
            vm.toString(nonce),
            ",\"calls\":",
            vm.toString(sRecorder.callCount()),
            "}"
        );
    }
}
