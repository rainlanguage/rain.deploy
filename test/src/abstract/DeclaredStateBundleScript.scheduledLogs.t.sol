// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";

/// The Base timelock is deployed at `DEPLOY_BLOCK` and schedules one call at
/// each of blocks 42123966 and 42124305, before `FORK_BLOCK`.
contract DeclaredStateBundleScriptScheduledLogsTest is Test {
    uint256 internal constant DEPLOY_BLOCK = 42111754;
    uint256 internal constant FORK_BLOCK = 42124400;
    address internal constant TIMELOCK = 0x93e4a14ec4d39cf55f23cc121cC810943588c872;

    function unpagedLogs() internal view returns (VmSafe.EthGetLogs[] memory) {
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = TimelockController.CallScheduled.selector;
        return vm.eth_getLogs(DEPLOY_BLOCK, FORK_BLOCK, TIMELOCK, topics);
    }

    function checkPagedMatchesUnpaged(uint256 pageBlocks) internal {
        vm.createSelectFork(LibRainDeploy.BASE, FORK_BLOCK);
        ExampleTimelockBundleScript script = new ExampleTimelockBundleScript(Safe(payable(makeAddr("safe"))));
        script.setLogsPageBlocks(pageBlocks);
        VmSafe.EthGetLogs[] memory paged = script.exposedScheduledLogs(TIMELOCK);
        VmSafe.EthGetLogs[] memory unpaged = unpagedLogs();
        assertEq(unpaged.length, 2);
        assertEq(paged.length, unpaged.length);
        assertEq(keccak256(abi.encode(paged)), keccak256(abi.encode(unpaged)));
    }

    function testPagedLogsMatchUnpagedAcrossSeparatePages() external {
        checkPagedMatchesUnpaged(300);
    }

    /// 12212 blocks after deploy is a multiple of 3053, so the first log opens a page.
    function testPagedLogsMatchUnpagedWithLogOpeningAPage() external {
        checkPagedMatchesUnpaged(3053);
    }

    /// 12213 blocks after deploy is a multiple of 4071, so the first log closes a page.
    function testPagedLogsMatchUnpagedWithLogClosingAPage() external {
        checkPagedMatchesUnpaged(4071);
    }

    function testPagedLogsMatchUnpagedInOnePage() external {
        checkPagedMatchesUnpaged(100000);
    }
}
