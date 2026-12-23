// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibBlockSearch} from "../../../src/lib/LibBlockSearch.sol";
import {LibMigrationRegistry} from "../../../src/lib/LibMigrationRegistry.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// Stale operations found from a live Base timelock's `CallScheduled` logs.
/// At `FORK_BLOCK` its logs show two operations the generator did not schedule
/// (index 0 does not call the pre-state checker): `UNRELATED`, ready
/// and not executed, and `DONE`, executed.
contract DeclaredStateBundleScriptStaleOperationsTest is Test {
    uint256 internal constant FORK_BLOCK = 42384426;
    TimelockController internal constant TIMELOCK =
        TimelockController(payable(0x93e4a14ec4d39cf55f23cc121cC810943588c872));
    uint256 internal constant LOGS_WINDOW = 29999;
    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant UNRELATED = 0x745347b0595cf380b756fc38f51124705b7866e5ae04bc30479661310d0a597b;
    bytes32 internal constant DONE = 0x889e3e03d85b1d59c4a5969aa1823345ede9e2d4225da61a692d28318048a30c;
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");

    Safe internal sSafe;
    ExampleTimelockBundleScript internal sScript;
    address internal sNewProposer;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE, FORK_BLOCK);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/PreStateChecker.sol/PreStateChecker.json"));
        }
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        vm.startPrank(address(TIMELOCK));
        TIMELOCK.grantRole(PROPOSER_ROLE, address(sSafe));
        TIMELOCK.grantRole(CANCELLER_ROLE, address(sSafe));
        TIMELOCK.grantRole(EXECUTOR_ROLE, address(0));
        vm.stopPrank();
        sNewProposer = makeAddr("newProposer");
        sScript = new ExampleTimelockBundleScript(sSafe);
        bytes32 namespace = sScript.NAMESPACE();
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        LibMigrationRegistry.approveV5(namespace, address(sSafe));
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        LibMigrationRegistry.approveV5(namespace, address(TIMELOCK));
        vm.createDir(sScript.BUNDLE_DIR(), true);
        sScript.setPathName("stale-operations");
        address[] memory proposers = new address[](2);
        proposers[0] = address(sSafe);
        proposers[1] = sNewProposer;
        address[] memory executors = new address[](1);
        address[] memory cancellers = new address[](1);
        cancellers[0] = address(sSafe);
        Resource[] memory resources = new Resource[](1);
        resources[0] = new TimelockResourceKind()
            .resource(
                "governance",
                TimelockDeclaration({
                timelock: address(TIMELOCK),
                codehash: address(TIMELOCK).codehash,
                minDelay: DELAY,
                proposers: proposers,
                executors: executors,
                cancellers: cancellers
            })
            );
        sScript.setResources(resources);
    }

    function loggedAtIndexZero(bytes32 id) internal returns (bool) {
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = TimelockController.CallScheduled.selector;
        uint256 deployBlock = LibBlockSearch.findDeployBlock(vm, address(TIMELOCK), address(TIMELOCK).codehash, 0);
        for (uint256 from = deployBlock; from <= block.number; from += LOGS_WINDOW) {
            uint256 to = from + LOGS_WINDOW - 1;
            if (to > block.number) to = block.number;
            VmSafe.EthGetLogs[] memory logs = vm.eth_getLogs(from, to, address(TIMELOCK), topics);
            for (uint256 i = 0; i < logs.length; i++) {
                if (logs[i].topics[1] != id || logs[i].topics[2] != bytes32(0)) continue;
                (address target,,,,) = abi.decode(logs[i].data, (address, uint256, bytes, bytes32, uint256));
                return target != LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS;
            }
        }
        return false;
    }

    function testPendingOperationNotScheduledByTheGeneratorIsNotCancelled() external {
        assertTrue(TIMELOCK.isOperationPending(UNRELATED));
        assertTrue(TIMELOCK.isOperationDone(DONE));
        assertTrue(loggedAtIndexZero(UNRELATED));

        SafeTx[] memory txs = sScript.bundle();

        assertEq(txs.length, 2);
        assertEq(txs[0].to, LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS);
        assertEq(txs[1].to, address(TIMELOCK));
        assertEq(bytes4(txs[1].data), TimelockController.scheduleBatch.selector);
        for (uint256 i = 0; i < txs.length; i++) {
            assertNotEq(txs[i].to, LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        }
    }

    function testRunLeavesTheUnrelatedPendingOperationAndConverges() external {
        sScript.run();

        assertTrue(TIMELOCK.isOperationPending(UNRELATED));
        assertTrue(TIMELOCK.isOperationDone(DONE));
        assertTrue(TIMELOCK.hasRole(PROPOSER_ROLE, sNewProposer));
    }
}
