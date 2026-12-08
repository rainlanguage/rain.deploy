// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {DeclaredState, LibDeclaredState, PlannedCall} from "../lib/LibDeclaredState.sol";
import {IPreStateChecker, PreStateCheck} from "../interface/IPreStateChecker.sol";

abstract contract DeclaredStatePlanScript is Script {
    function declaredState() internal virtual returns (DeclaredState memory);

    function expectedStateDir() internal pure virtual returns (string memory);

    function run() external {
        DeclaredState memory state = declaredState();
        vm.writeFile(
            string.concat(expectedStateDir(), "/", vm.toString(state.chainId), ".json"),
            LibDeclaredState.expectedStateJson(state)
        );
        PlannedCall[] memory calls = LibDeclaredState.plan(state);
        PreStateCheck[] memory checks = LibDeclaredState.preStateChecks(state);
        console2.log(LibDeclaredState.describePlan(calls));
        console2.log("pre-state guard:");
        console2.logBytes(abi.encodeCall(IPreStateChecker.check, (checks)));
    }
}
