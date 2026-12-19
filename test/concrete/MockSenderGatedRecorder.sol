// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

/// Records every call from `ALLOWED` and refuses every other sender.
contract MockSenderGatedRecorder {
    struct Call {
        address caller;
        bytes data;
    }

    error SenderRefused(address sender);

    address public immutable ALLOWED;
    Call[] internal sCalls;

    constructor(address allowed) {
        ALLOWED = allowed;
    }

    fallback() external {
        if (msg.sender != ALLOWED) revert SenderRefused(msg.sender);
        sCalls.push(Call({caller: msg.sender, data: msg.data}));
    }

    function callCount() external view returns (uint256) {
        return sCalls.length;
    }

    function calls(uint256 i) external view returns (Call memory) {
        return sCalls[i];
    }
}
