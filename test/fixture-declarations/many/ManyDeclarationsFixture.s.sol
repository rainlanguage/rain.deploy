// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../../../src/interface/IMigrationScript.sol";

/// @dev A library in the same file that also answers `declaration`.
library LibManyDeclarationsFixture {
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({
            id: keccak256("test/fixture-declarations/many/ManyDeclarationsFixture.s.sol"), onto: MIGRATION_HEAD_GENESIS
        });
    }
}

/// @dev A script whose file holds a second declaring artifact.
contract ManyDeclarationsFixture is IMigrationScript {
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({
            id: keccak256("test/fixture-declarations/many/ManyDeclarationsFixture.s.sol"), onto: MIGRATION_HEAD_GENESIS
        });
    }
}
