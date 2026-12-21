// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MultiChainDeclaredStateBundleScript} from "../../concrete/MultiChainDeclaredStateBundleScript.sol";

contract DeclaredStateBundleScriptDeclaredStateTest is Test {
    /// Distinct chain ids, each with its own root Safe, so the selected entry is identifiable.
    function declarations(uint64[] memory seeds) internal returns (uint256[] memory, address[] memory) {
        uint256[] memory chainIds = new uint256[](seeds.length);
        address[] memory rootSafes = new address[](seeds.length);
        for (uint256 i = 0; i < seeds.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                vm.assume(seeds[i] != seeds[j]);
            }
            chainIds[i] = seeds[i];
            rootSafes[i] = makeAddr(vm.toString(i));
        }
        return (chainIds, rootSafes);
    }

    function testDeclaredStateIsTheCurrentChainsEntry(uint64[] memory seeds, uint256 pick) external {
        vm.assume(seeds.length > 0);
        (uint256[] memory chainIds, address[] memory rootSafes) = declarations(seeds);
        uint256 index = bound(pick, 0, chainIds.length - 1);
        vm.chainId(chainIds[index]);
        DeclaredState memory state = new MultiChainDeclaredStateBundleScript(chainIds, rootSafes).exposedDeclaredState();
        assertEq(state.chainId, chainIds[index]);
        assertEq(state.rootSafe, rootSafes[index]);
    }

    function testNoEntryForTheCurrentChainReverts(uint64[] memory seeds, uint64 chainId) external {
        (uint256[] memory chainIds, address[] memory rootSafes) = declarations(seeds);
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(chainIds[i] != chainId);
        }
        vm.chainId(chainId);
        MultiChainDeclaredStateBundleScript script = new MultiChainDeclaredStateBundleScript(chainIds, rootSafes);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStateBundleScript.NoDeclaredStateForChain.selector, chainId));
        script.exposedDeclaredState();
    }

    /// Refused on every chain, whether or not the current chain is the duplicated one or declared at all.
    function testTwoEntriesForOneChainRevert(uint64[] memory seeds, uint256 pickA, uint256 pickB, uint64 chainId)
        external
    {
        vm.assume(seeds.length > 1);
        (uint256[] memory chainIds, address[] memory rootSafes) = declarations(seeds);
        uint256 a = bound(pickA, 0, chainIds.length - 1);
        uint256 b = bound(pickB, 0, chainIds.length - 1);
        vm.assume(a != b);
        chainIds[b] = chainIds[a];
        vm.chainId(chainId);
        MultiChainDeclaredStateBundleScript script = new MultiChainDeclaredStateBundleScript(chainIds, rootSafes);
        vm.expectRevert(
            abi.encodeWithSelector(DeclaredStateBundleScript.DuplicateDeclaredStateForChain.selector, chainIds[a])
        );
        script.exposedDeclaredState();
    }
}
