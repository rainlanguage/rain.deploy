// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {IRecordScriptHooks} from "../../../src/abstract/RootLineRecordScriptTest.sol";
import {MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {LocalRootLineRecordScriptTest} from "../../abstract/LocalRootLineRecordScriptTest.sol";
import {
    RECORD_ONTO_GENESIS_FIXTURE,
    RecordOntoGenesisFixtureScript
} from "../../concrete/RecordOntoGenesisFixtureScript.sol";

/// @dev The root line contract held by a record onto genesis.
contract RootLineRecordOntoGenesisScriptTest is LocalRootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new RecordOntoGenesisFixtureScript(sSafe)));
    }

    function declaredId() internal pure override returns (bytes32) {
        return RECORD_ONTO_GENESIS_FIXTURE;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return MIGRATION_HEAD_GENESIS;
    }

    function landOnto() internal override {}
}
