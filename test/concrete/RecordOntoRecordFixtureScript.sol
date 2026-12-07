// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {RootLineRecordFixtureScript} from "../abstract/RootLineRecordFixtureScript.sol";
import {RECORD_ONTO_GENESIS_FIXTURE} from "./RecordOntoGenesisFixtureScript.sol";

bytes32 constant RECORD_ONTO_RECORD_FIXTURE = keccak256("test/concrete/RecordOntoRecordFixtureScript.sol");

/// @dev The second record on the fixture line, onto the first.
contract RecordOntoRecordFixtureScript is RootLineRecordFixtureScript {
    constructor(Safe bundleSafe) RootLineRecordFixtureScript(bundleSafe) {}

    function declaredId() internal pure override returns (bytes32) {
        return RECORD_ONTO_RECORD_FIXTURE;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return RECORD_ONTO_GENESIS_FIXTURE;
    }
}
