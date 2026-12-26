// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {ITimelockControllerState} from "./LibTimelockController.sol";

library LibRootSafeReach {
    error HolderOutOfReach(address target, address holder);

    /// Whether `holder` is the root Safe or a timelock the root Safe proposes on.
    function reaches(address rootSafe, address holder) internal view returns (bool) {
        if (holder == rootSafe) return true;
        // slither-disable-next-line low-level-calls
        (bool named, bytes memory proposerRole) =
            holder.staticcall(abi.encodeCall(ITimelockControllerState.PROPOSER_ROLE, ()));
        if (!named || proposerRole.length != 32) return false;
        // slither-disable-next-line low-level-calls
        (bool answered, bytes memory proposes) =
            holder.staticcall(abi.encodeCall(IAccessControl.hasRole, (abi.decode(proposerRole, (bytes32)), rootSafe)));
        return answered && proposes.length == 32 && abi.decode(proposes, (uint256)) == 1;
    }

    /// Zero when the root Safe holds the authority over `target` itself, and
    /// `holder` when it is a timelock the root Safe proposes on. Any other
    /// holder would need a second signer.
    function timelock(address rootSafe, address target, address holder) internal view returns (address) {
        if (!reaches(rootSafe, holder)) revert HolderOutOfReach(target, holder);
        return holder == rootSafe ? address(0) : holder;
    }
}
