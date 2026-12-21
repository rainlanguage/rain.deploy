// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeclaredState, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {LibRainDeploy, SupportedNetwork} from "../lib/LibRainDeploy.sol";
import {DeclaredStateBundleScript} from "./DeclaredStateBundleScript.sol";
import {DeclaredStatesBundleScript} from "../concrete/DeclaredStatesBundleScript.sol";

/// @title DeclaredStateConvergesTest
/// @notice On every declared chain, forked at the pinned block, the bundle and
/// its timelocked batch take the chain to the declared state: the re-plan is
/// empty and every resource's safety check holds. A consumer overrides
/// `declaredStates()` only.
abstract contract DeclaredStateConvergesTest is Test {
    error NoNetworkForChain(uint256 chainId);

    function declaredStates() internal virtual returns (DeclaredState[] memory);

    /// Forks the chain at its latest block.
    function fork(uint256 chainId) internal virtual {
        vm.createSelectFork(vm.rpcUrl(networkName(chainId)));
    }

    function bundleScript() internal virtual returns (DeclaredStateBundleScript) {
        return new DeclaredStatesBundleScript(declaredStates());
    }

    function networkName(uint256 chainId) internal pure returns (string memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.supportedNetworkConfigs();
        for (uint256 i = 0; i < nets.length; i++) {
            if (nets[i].chainId == chainId) return nets[i].name;
        }
        revert NoNetworkForChain(chainId);
    }

    function testEveryDeclaredChainConverges() external {
        DeclaredState[] memory states = declaredStates();
        assertGt(states.length, 0);
        for (uint256 i = 0; i < states.length; i++) {
            fork(states[i].chainId);
            bundleScript().run();
            assertEq(LibDeclaredState.plan(vm, declaredStates()[i]).calls.length, 0, networkName(states[i].chainId));
        }
    }
}
