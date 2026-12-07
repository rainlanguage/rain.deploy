// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {MIGRATION_HEAD_GENESIS} from "../../src/interface/IMigrationRegistryV5.sol";
import {RootLineRecordFixtureScript} from "../abstract/RootLineRecordFixtureScript.sol";

bytes32 constant RECORD_ONTO_GENESIS_FIXTURE = keccak256("test/concrete/RecordOntoGenesisFixtureScript.sol");

/// @dev The first record on the fixture line.
contract RecordOntoGenesisFixtureScript is RootLineRecordFixtureScript {
    constructor(Safe bundleSafe) RootLineRecordFixtureScript(bundleSafe) {}

    function declaredId() internal pure override returns (bytes32) {
        return RECORD_ONTO_GENESIS_FIXTURE;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return MIGRATION_HEAD_GENESIS;
    }
}
