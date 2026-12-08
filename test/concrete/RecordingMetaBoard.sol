// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {IMetaBoardV1_2} from "rain-metadata-0.1.46/src/interface/unstable/IMetaBoardV1_2.sol";
import {LocalForkVm} from "./LocalForkVm.sol";

struct RecordedMetaEmission {
    uint256 chainId;
    address broadcaster;
    bytes32 subject;
    bytes meta;
}

/// @title RecordingMetaBoard
/// @notice Records each emission with the account `LocalForkVm` is broadcasting as when it is made.
contract RecordingMetaBoard is IMetaBoardV1_2 {
    LocalForkVm internal immutable I_FORK_VM;
    RecordedMetaEmission[] internal sEmissions;

    constructor(LocalForkVm forkVm) {
        I_FORK_VM = forkVm;
    }

    function emitMeta(bytes32 subject, bytes calldata meta) external {
        sEmissions.push(
            RecordedMetaEmission({
                chainId: block.chainid, broadcaster: I_FORK_VM.sBroadcaster(), subject: subject, meta: meta
            })
        );
        emit MetaV1_2(msg.sender, subject, meta);
    }

    function emissions() external view returns (RecordedMetaEmission[] memory) {
        return sEmissions;
    }
}
