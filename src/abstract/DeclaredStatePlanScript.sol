// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {DeclaredState, LibDeclaredState, PlannedCall} from "../lib/LibDeclaredState.sol";

abstract contract DeclaredStatePlanScript is Script {
    function declaredState() internal view virtual returns (DeclaredState memory);

    function expectedStateDir() internal pure virtual returns (string memory);

    function run() external {
        DeclaredState memory state = declaredState();
        vm.writeFile(
            string.concat(expectedStateDir(), "/", vm.toString(state.chainId), ".json"),
            LibDeclaredState.expectedStateJson(vm, state)
        );
        PlannedCall[] memory calls = LibDeclaredState.plan(state);
        console2.log(LibDeclaredState.describePlan(vm, calls));
    }
}
