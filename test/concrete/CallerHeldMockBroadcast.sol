// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../test/lib/LibEncodableDeploySuite.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {MockCreate2Deploy} from "./MockCreate2Deploy.sol";

/// `broadcastSuite` over the declared release, as `run()` selects it.
contract CallerHeldMockBroadcast is MockCreate2Deploy {
    /// @param forkVm The Vm to fork and broadcast with.
    /// @return The hashes of the declared release and the declaration before, then after, the broadcast.
    function broadcastRelease(Vm forkVm, string[] memory networks, uint256 key)
        external
        returns (bytes32, bytes32, bytes32, bytes32)
    {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = d.released[0];
        bytes32 suiteBefore = keccak256(abi.encode(LibEncodableDeploySuite.encodable(suite)));
        bytes32 declarationBefore = keccak256(abi.encode(LibEncodableDeploySuite.encodable(d.released), d.networks));
        broadcastSuite(d, forkVm, suite, networks, key);
        return
            (
                suiteBefore,
                keccak256(abi.encode(LibEncodableDeploySuite.encodable(suite))),
                declarationBefore,
                keccak256(abi.encode(LibEncodableDeploySuite.encodable(d.released), d.networks))
            );
    }
}
