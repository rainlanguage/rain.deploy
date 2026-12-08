// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// @title MockScriptedAnswer
/// @notice Answers every unknown call by returning, or reverting with, the raw
/// bytes last set.
contract MockScriptedAnswer {
    bool internal sReverts;
    bytes internal sAnswer;

    function setAnswer(bool reverts, bytes memory answer) external {
        sReverts = reverts;
        sAnswer = answer;
    }

    fallback() external {
        bytes memory answer = sAnswer;
        if (sReverts) {
            assembly ("memory-safe") {
                revert(add(answer, 0x20), mload(answer))
            }
        }
        assembly ("memory-safe") {
            return(add(answer, 0x20), mload(answer))
        }
    }
}
