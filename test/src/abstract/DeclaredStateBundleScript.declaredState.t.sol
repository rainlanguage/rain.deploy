// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MultiChainDeclaredStateBundleScript} from "../../concrete/MultiChainDeclaredStateBundleScript.sol";

contract DeclaredStateBundleScriptDeclaredStateTest is Test {
    function testDeclaredStateIsTheCurrentChainsEntry(uint256[] memory chainIds, uint256 pick) external {
        vm.assume(chainIds.length > 0);
        uint256 chainId = chainIds[bound(pick, 0, chainIds.length - 1)];
        vm.assume(chainId <= type(uint64).max);
        vm.chainId(chainId);
        DeclaredState memory state = new MultiChainDeclaredStateBundleScript(chainIds).exposedDeclaredState();
        assertEq(state.chainId, chainId);
        assertEq(state.rootSafe, address(uint160(chainId)));
    }

    function testNoEntryForTheCurrentChainReverts(uint256[] memory chainIds, uint64 chainId) external {
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(chainIds[i] != chainId);
        }
        vm.chainId(chainId);
        MultiChainDeclaredStateBundleScript script = new MultiChainDeclaredStateBundleScript(chainIds);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStateBundleScript.NoDeclaredStateForChain.selector, chainId));
        script.exposedDeclaredState();
    }
}
