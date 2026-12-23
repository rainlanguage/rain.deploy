// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {IPreStateChecker} from "../interface/IPreStateChecker.sol";
import {DeclaredStates} from "./DeclaredStates.sol";

abstract contract DeclaredStatePlanScript is Script, DeclaredStates {
    function expectedStateDir() internal pure virtual returns (string memory);

    /// Every declared chain's file, whatever chain the script runs on, or none where a root Safe is undeclared.
    function writeExpectedStates() public {
        DeclaredState[] memory states = distinctDeclaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            LibDeclaredState.requireDeclaredRootSafe(states[i]);
        }
        for (uint256 i = 0; i < states.length; i++) {
            vm.writeFile(
                string.concat(expectedStateDir(), "/", vm.toString(states[i].chainId), ".json"),
                LibDeclaredState.expectedStateJson(states[i])
            );
        }
    }

    function run() external {
        writeExpectedStates();
        DeclaredStatePlan memory planned = LibDeclaredState.plan(vm, declaredState());
        console2.log(LibDeclaredState.describePlan(planned.calls));
        console2.log("pre-state guard:");
        console2.logBytes(abi.encodeCall(IPreStateChecker.check, (planned.checks)));
    }
}
