// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {IMigrationScript, ScriptDeclaration} from "../../../src/interface/IMigrationScript.sol";

/// @dev Onto the genesis record on chain 1; onto the third record elsewhere.
contract BLineFixture is IMigrationScript {
    function declaration(uint256 chainId) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({
            id: keccak256("test/fixture-declarations/line/BLineFixture.s.sol"),
            onto: chainId == 1
                ? keccak256("test/fixture-declarations/line/ALineGenesisFixture.s.sol")
                : keccak256("test/fixture-declarations/line/CLineFixture.s.sol")
        });
    }
}
