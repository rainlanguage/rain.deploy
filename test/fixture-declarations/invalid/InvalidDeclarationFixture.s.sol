// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../../../src/interface/IMigrationScript.sol";

/// @dev A migration that declares no record.
contract InvalidDeclarationFixture is IMigrationScript {
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({id: 0, onto: MIGRATION_HEAD_GENESIS});
    }
}
