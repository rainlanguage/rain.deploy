// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibBlockSearch} from "../../../src/lib/LibBlockSearch.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";

contract LocalOnly {}

contract LibBlockSearchFindRemoteDeployBlockTest is Test {
    uint256 internal constant FORK_BLOCK = 42384426;
    address internal constant TIMELOCK = 0x93e4a14ec4d39cf55f23cc121cC810943588c872;

    function testRemoteDeployBlockIsFirstBlockWithCode() external {
        vm.createSelectFork(LibRainDeploy.BASE, FORK_BLOCK);
        (bool deployed, uint256 deployBlock) = LibBlockSearch.findRemoteDeployBlock(vm, TIMELOCK);
        assertTrue(deployed);
        assertEq(block.number, FORK_BLOCK);

        vm.createSelectFork(LibRainDeploy.BASE, deployBlock);
        assertGt(TIMELOCK.code.length, 0);
        vm.createSelectFork(LibRainDeploy.BASE, deployBlock - 1);
        assertEq(TIMELOCK.code.length, 0);
    }

    function testLocallyDeployedContractHasNoRemoteDeployBlock() external {
        vm.createSelectFork(LibRainDeploy.BASE, FORK_BLOCK);
        address local = address(new LocalOnly());
        assertGt(local.code.length, 0);
        (bool deployed, uint256 deployBlock) = LibBlockSearch.findRemoteDeployBlock(vm, local);
        assertFalse(deployed);
        assertEq(deployBlock, 0);
    }
}
