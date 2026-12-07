// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {IRecordScriptHooks} from "../../../src/abstract/RootLineRecordScriptTest.sol";
import {RootLineRecordOntoRecordScriptTest} from "../../../src/abstract/RootLineRecordOntoRecordScriptTest.sol";
import {MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {LocalRootLineRecordScriptTest} from "../../abstract/LocalRootLineRecordScriptTest.sol";
import {RECORD_ONTO_GENESIS_FIXTURE} from "../../concrete/RecordOntoGenesisFixtureScript.sol";
import {
    RECORD_ONTO_RECORD_FIXTURE,
    RecordOntoRecordFixtureScript
} from "../../concrete/RecordOntoRecordFixtureScript.sol";

/// @dev The root line contract held by a record onto another record.
contract RootLineRecordOntoRecordFixtureScriptTest is
    LocalRootLineRecordScriptTest,
    RootLineRecordOntoRecordScriptTest
{
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new RecordOntoRecordFixtureScript(sSafe)));
    }

    function declaredId() internal pure override returns (bytes32) {
        return RECORD_ONTO_RECORD_FIXTURE;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return RECORD_ONTO_GENESIS_FIXTURE;
    }

    function landOnto() internal override {
        record(safeAddress(), RECORD_ONTO_GENESIS_FIXTURE, MIGRATION_HEAD_GENESIS);
    }
}
