// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MIGRATION_HEAD_GENESIS} from "../../../src/interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../../../src/interface/IMigrationScript.sol";

/// @dev Onto the genesis record on chain 1, onto genesis itself elsewhere: a fork on every chain but 1.
contract BForkedOffChainOneFixture is IMigrationScript {
    function declaration(uint256 chainId) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({
            id: keccak256("test/fixture-declarations/forked/BForkedOffChainOneFixture.s.sol"),
            onto: chainId == 1
                ? keccak256("test/fixture-declarations/forked/AForkedGenesisFixture.s.sol")
                : MIGRATION_HEAD_GENESIS
        });
    }
}
