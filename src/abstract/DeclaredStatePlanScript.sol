// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../lib/LibDeclaredStateBundle.sol";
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

    /// One file per declared chain, the `subgraph-snapshot` tool's input for that chain.
    function writeSubgraphObservations() public {
        DeclaredState[] memory states = distinctDeclaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            vm.writeFile(
                string.concat(expectedStateDir(), "/", vm.toString(states[i].chainId), ".subgraph-sets.json"),
                LibDeclaredState.subgraphObservationsJson(states[i])
            );
        }
    }

    /// One file per declared chain, the `subgraph-snapshot` tool's data sources for that chain.
    function writeSubgraphDataSources() public {
        DeclaredState[] memory states = distinctDeclaredStates();
        for (uint256 i = 0; i < states.length; i++) {
            vm.writeFile(
                string.concat(expectedStateDir(), "/", vm.toString(states[i].chainId), ".subgraph-sources.json"),
                LibDeclaredState.subgraphDataSourcesJson(states[i])
            );
        }
    }

    function run() external {
        writeExpectedStates();
        writeSubgraphObservations();
        writeSubgraphDataSources();
        DeclaredStatePlan memory planned = plan(vm, declaredState());
        console2.log(LibDeclaredState.describePlan(planned.calls));
        console2.log("pre-state guard:");
        console2.logBytes(abi.encodeCall(IPreStateChecker.check, (planned.checks)));
        if (planned.expectations.length != 0) {
            console2.log(LibDeclaredStateBundle.expectationsDescription(planned));
            console2.logBytes(LibDeclaredStateBundle.expectationsCalldata(planned));
        }
    }
}
