// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/lib/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockCallRecorder} from "../../concrete/MockCallRecorder.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// `DeclaredStateBundleScript.run()` driving timelocked calls through real
/// `TimelockController`s whose proposer and canceller is a real Safe v1.4.1 on
/// a Base fork.
contract DeclaredStateBundleScriptTimelockTest is Test {
    uint256 internal constant DELAY_ONE = 2 days;
    uint256 internal constant DELAY_TWO = 5 days;
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");

    Safe internal sSafe;
    PreStateChecker internal sChecker;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    TimelockResourceKind internal sTimelockKind;
    TimelockController internal sTimelockOne;
    TimelockController internal sTimelockTwo;
    MockOwnable internal sOwned;
    ExampleTimelockBundleScript internal sScript;
    address internal sNext;
    address internal sNewProposer;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        sChecker = new PreStateChecker();
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sTimelockOne = new TimelockController(DELAY_ONE, one(address(sSafe)), one(address(0)), address(0));
        sTimelockTwo = new TimelockController(DELAY_TWO, one(address(sSafe)), one(address(0)), address(0));
        sOwned = new MockOwnable(address(sSafe));
        sNext = makeAddr("next");
        sNewProposer = makeAddr("newProposer");
        sScript = new ExampleTimelockBundleScript(sSafe, address(sChecker));
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function useRound(string memory roundName) internal {
        sScript.setRound(roundName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", roundName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        vm.writeFile(sExecutePath, "stale");
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function governance(string memory label, TimelockController timelock, uint256 delay)
        internal
        view
        returns (Resource memory)
    {
        address[] memory proposers = new address[](2);
        proposers[0] = address(sSafe);
        proposers[1] = sNewProposer;
        return sTimelockKind.resource(
            label,
            TimelockDeclaration({
                timelock: address(timelock),
                minDelay: delay,
                proposers: proposers,
                executors: one(address(0)),
                cancellers: one(address(sSafe))
            })
        );
    }

    function vault() internal view returns (Resource memory) {
        return sOwnerKind.resource("vault", OwnerDeclaration({target: address(sOwned), owner: sNext}));
    }

    function declare(Resource[] memory resources) internal returns (bytes32) {
        sScript.setResources(resources);
        return keccak256(
            bytes(
                LibDeclaredState.expectedStateJson(
                    DeclaredState({chainId: block.chainid, rootSafe: address(sSafe), resources: resources})
                )
            )
        );
    }

    function governanceAndVault() internal returns (bytes32) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = governance("governance", sTimelockOne, DELAY_ONE);
        resources[1] = vault();
        return declare(resources);
    }

    function observed(address target, bytes memory data, bytes memory returnData)
        internal
        pure
        returns (PreStateCheck memory)
    {
        return PreStateCheck({target: target, data: data, expectedResultHash: keccak256(abi.encode(true, returnData))});
    }

    function governanceChecks(TimelockController timelock, uint256 delay)
        internal
        view
        returns (PreStateCheck[] memory)
    {
        address t = address(timelock);
        PreStateCheck[] memory checks = new PreStateCheck[](5);
        checks[0] = observed(t, abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(delay));
        checks[1] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, address(sSafe))), abi.encode(true));
        checks[2] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, sNewProposer)), abi.encode(false));
        checks[3] = observed(t, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))), abi.encode(true));
        checks[4] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, address(sSafe))), abi.encode(true));
        return checks;
    }

    function vaultCheck(address owner) internal view returns (PreStateCheck memory) {
        return observed(address(sOwned), abi.encodeCall(Ownable.owner, ()), abi.encode(owner));
    }

    function concat(PreStateCheck[] memory a, PreStateCheck[] memory b) internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory out = new PreStateCheck[](a.length + b.length);
        for (uint256 i = 0; i < a.length; i++) {
            out[i] = a[i];
        }
        for (uint256 i = 0; i < b.length; i++) {
            out[a.length + i] = b[i];
        }
        return out;
    }

    function single(PreStateCheck memory check) internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory out = new PreStateCheck[](1);
        out[0] = check;
        return out;
    }

    struct ExpectedBatch {
        address[] targets;
        uint256[] values;
        bytes[] payloads;
        bytes32 salt;
        bytes32 id;
    }

    /// The guard over `checks`, then the grant of the new proposer.
    function expectedBatch(TimelockController timelock, PreStateCheck[] memory checks, bytes32 stateHash)
        internal
        view
        returns (ExpectedBatch memory)
    {
        address[] memory targets = new address[](2);
        targets[0] = address(sChecker);
        targets[1] = address(timelock);
        bytes[] memory payloads = new bytes[](2);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (checks));
        payloads[1] = abi.encodeCall(IAccessControl.grantRole, (PROPOSER_ROLE, sNewProposer));
        uint256[] memory values = new uint256[](2);
        bytes32 salt = keccak256(abi.encode(stateHash, address(timelock)));
        return ExpectedBatch({
            targets: targets,
            values: values,
            payloads: payloads,
            salt: salt,
            id: timelock.hashOperationBatch(targets, values, payloads, bytes32(0), salt)
        });
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function scheduleTx(TimelockController timelock, ExpectedBatch memory batch, uint256 delay)
        internal
        pure
        returns (SafeTx memory)
    {
        return callTx(
            address(timelock),
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt, delay)
            )
        );
    }

    function recordTx(bytes32 stateHash) internal view returns (SafeTx memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] =
            Prerequisite({writer: address(sSafe), namespace: sScript.NAMESPACE(), migration: MIGRATION_HEAD_GENESIS});
        return callTx(
            address(sRegistry),
            abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (address(sSafe), sScript.NAMESPACE(), keccak256(abi.encode(stateHash, block.number)), prerequisites, "")
            )
        );
    }

    /// Run the script, then roll the chain back and apply its bundle from the
    /// Safe: the operation is scheduled and nothing else has happened.
    function scheduleThroughScript() internal {
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sBundlePath));
        LibSafeFork.executeBundle(vm, sSafe, txs);
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        assertFalse(vm.exists(sExecutePath));
    }

    function testUnsetWritesBundleWithScheduleAndSimulatedExecuteConverges() external {
        useRound("unset");
        bytes32 stateHash = governanceAndVault();
        ExpectedBatch memory batch = expectedBatch(
            sTimelockOne, concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(sNext))), stateHash
        );
        SafeTx[] memory expected = new SafeTx[](4);
        expected[0] = callTx(
            address(sChecker),
            abi.encodeCall(
                IPreStateChecker.check,
                (concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(address(sSafe)))))
            )
        );
        expected[1] = callTx(address(sOwned), abi.encodeCall(Ownable.transferOwnership, (sNext)));
        expected[2] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[3] = recordTx(stateHash);
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);

        assertEq(sScript.run(), expectedHash);

        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        string memory record = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(record, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonAddress(record, ".operations[0].timelock"), address(sTimelockOne));
        assertEq(vm.parseJsonBytes32(record, ".operations[0].salt"), batch.salt);
        assertEq(vm.parseJsonBytes32(record, ".operations[0].operationId"), batch.id);
        assertFalse(vm.keyExistsJson(record, ".operations[1]"));
        assertFalse(vm.exists(sExecutePath));

        assertEq(sSafe.nonce(), nonce + 1);
        assertTrue(sTimelockOne.isOperationDone(batch.id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(sOwned.owner(), sNext);
    }

    function testWaitingKeepsTheScheduledIdAndWritesNothing() external {
        useRound("waiting");
        bytes32 stateHash = governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        assertEq(
            id,
            expectedBatch(
                sTimelockOne, concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(sNext))), stateHash
            )
            .id
        );
        assertTrue(sTimelockOne.isOperationPending(id));
        assertFalse(sTimelockOne.isOperationReady(id));
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.run(), bytes32(0));

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertTrue(sTimelockOne.isOperationPending(id));
        assertFalse(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testReadyExecutesAndWritesPermissionlessExecute() external {
        useRound("ready");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");

        assertEq(sScript.run(), id);

        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        string memory executes = vm.readFile(sExecutePath);
        assertEq(vm.parseJsonUint(executes, "$[0].chainId"), block.chainid);
        assertEq(vm.parseJsonAddress(executes, "$[0].to"), address(sTimelockOne));
        assertEq(vm.parseJsonString(executes, "$[0].value"), "0");
        assertEq(vm.parseJsonBytes32(executes, "$[0].operationId"), id);
        assertFalse(vm.keyExistsJson(executes, "$[1]"));
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testExecuteJsonDataExecutesTheOperationFromAnyone() external {
        useRound("execute-data");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        bytes memory data = vm.parseJsonBytes(vm.readFile(sExecutePath), "$[0].data");

        vm.prank(makeAddr("anyone"));
        (bool success, bytes memory reason) = address(sTimelockOne).call(data);
        assertEq(reason, "");
        assertTrue(success);
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testDoneWithDriftReverts() external {
        useRound("done-drift");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        sScript.run();
        vm.prank(address(sTimelockOne));
        sTimelockOne.revokeRole(PROPOSER_ROLE, sNewProposer);

        vm.expectRevert(abi.encodeWithSelector(DeclaredStateBundleScript.OperationDoneButPlanNotEmpty.selector, id));
        sScript.run();
    }

    function testDirectCallsWhileScheduledRevert() external {
        useRound("direct-while-scheduled");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        vm.prank(sNext);
        sOwned.transferOwnership(address(sSafe));

        vm.expectRevert(
            abi.encodeWithSelector(DeclaredStateBundleScript.DirectCallsWhileOperationScheduled.selector, id, 1)
        );
        sScript.run();
    }

    function testStalePendingOperationIsCancelledBesideTheSchedule() external {
        useRound("stale");
        Resource[] memory resources = new Resource[](1);
        resources[0] = governance("governance", sTimelockOne, DELAY_ONE);
        bytes32 stateHash = declare(resources);
        MockCallRecorder recorder = new MockCallRecorder();
        vm.prank(address(sSafe));
        sTimelockOne.schedule(address(recorder), 0, "old", bytes32(0), keccak256("old"), DELAY_ONE);
        bytes32 stale = sTimelockOne.hashOperation(address(recorder), 0, "old", bytes32(0), keccak256("old"));
        bytes32[] memory known = new bytes32[](2);
        known[0] = keccak256("never scheduled");
        known[1] = stale;
        sScript.setKnownOperations(known);

        ExpectedBatch memory batch = expectedBatch(sTimelockOne, governanceChecks(sTimelockOne, DELAY_ONE), stateHash);
        SafeTx[] memory expected = new SafeTx[](4);
        expected[0] = callTx(
            address(sChecker), abi.encodeCall(IPreStateChecker.check, (governanceChecks(sTimelockOne, DELAY_ONE)))
        );
        expected[1] = callTx(address(sTimelockOne), abi.encodeCall(TimelockController.cancel, (stale)));
        expected[2] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[3] = recordTx(stateHash);

        sScript.run();

        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        assertEq(uint256(sTimelockOne.getOperationState(stale)), uint256(TimelockController.OperationState.Unset));
        assertTrue(sTimelockOne.isOperationDone(batch.id));
    }

    function testKnownOperationsNotPendingAreNotCancelled() external {
        useRound("known-not-pending");
        bytes32 stateHash = governanceAndVault();
        bytes32[] memory known = new bytes32[](1);
        known[0] = keccak256("never scheduled");
        sScript.setKnownOperations(known);
        ExpectedBatch memory batch = expectedBatch(
            sTimelockOne, concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(sNext))), stateHash
        );

        sScript.run();

        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sBundlePath));
        assertEq(txs.length, 4);
        assertEq(txs[2].data, scheduleTx(sTimelockOne, batch, DELAY_ONE).data);
    }

    function testTwoTimelocksGiveTwoBatchesWithTheirOwnIds() external {
        useRound("two-timelocks");
        Resource[] memory resources = new Resource[](3);
        resources[0] = governance("governance-one", sTimelockOne, DELAY_ONE);
        resources[1] = governance("governance-two", sTimelockTwo, DELAY_TWO);
        resources[2] = vault();
        bytes32 stateHash = declare(resources);
        ExpectedBatch memory batchOne = expectedBatch(
            sTimelockOne, concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(sNext))), stateHash
        );
        ExpectedBatch memory batchTwo = expectedBatch(
            sTimelockTwo, concat(governanceChecks(sTimelockTwo, DELAY_TWO), single(vaultCheck(sNext))), stateHash
        );
        assertTrue(batchOne.id != batchTwo.id);
        assertTrue(batchOne.salt != batchTwo.salt);
        SafeTx[] memory expected = new SafeTx[](5);
        expected[0] = callTx(
            address(sChecker),
            abi.encodeCall(
                IPreStateChecker.check,
                (concat(
                        concat(governanceChecks(sTimelockOne, DELAY_ONE), governanceChecks(sTimelockTwo, DELAY_TWO)),
                        single(vaultCheck(address(sSafe)))
                    ))
            )
        );
        expected[1] = callTx(address(sOwned), abi.encodeCall(Ownable.transferOwnership, (sNext)));
        expected[2] = scheduleTx(sTimelockOne, batchOne, DELAY_ONE);
        expected[3] = scheduleTx(sTimelockTwo, batchTwo, DELAY_TWO);
        expected[4] = recordTx(stateHash);

        sScript.run();

        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        string memory record = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonAddress(record, ".operations[0].timelock"), address(sTimelockOne));
        assertEq(vm.parseJsonBytes32(record, ".operations[0].salt"), batchOne.salt);
        assertEq(vm.parseJsonBytes32(record, ".operations[0].operationId"), batchOne.id);
        assertEq(vm.parseJsonAddress(record, ".operations[1].timelock"), address(sTimelockTwo));
        assertEq(vm.parseJsonBytes32(record, ".operations[1].salt"), batchTwo.salt);
        assertEq(vm.parseJsonBytes32(record, ".operations[1].operationId"), batchTwo.id);
        assertFalse(vm.keyExistsJson(record, ".operations[2]"));
        assertTrue(sTimelockOne.isOperationDone(batchOne.id));
        assertTrue(sTimelockTwo.isOperationDone(batchTwo.id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
        assertTrue(sTimelockTwo.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testTwoTimelocksReadyAtDifferentTimesExecuteSeparately() external {
        useRound("two-timelocks-ready");
        Resource[] memory resources = new Resource[](2);
        resources[0] = governance("governance-one", sTimelockOne, DELAY_ONE);
        resources[1] = governance("governance-two", sTimelockTwo, DELAY_TWO);
        declare(resources);
        scheduleThroughScript();
        string memory record = vm.readFile(sRecordPath);
        bytes32 idOne = vm.parseJsonBytes32(record, ".operations[0].operationId");
        bytes32 idTwo = vm.parseJsonBytes32(record, ".operations[1].operationId");
        vm.warp(sTimelockOne.getTimestamp(idOne));
        vm.roll(block.number + 1);

        assertEq(sScript.run(), idOne);

        string memory executes = vm.readFile(sExecutePath);
        assertEq(vm.parseJsonBytes32(executes, "$[0].operationId"), idOne);
        assertFalse(vm.keyExistsJson(executes, "$[1]"));
        assertTrue(sTimelockOne.isOperationDone(idOne));
        assertTrue(sTimelockTwo.isOperationPending(idTwo));

        vm.warp(sTimelockTwo.getTimestamp(idTwo));
        assertEq(sScript.run(), idTwo);
        assertTrue(sTimelockTwo.isOperationDone(idTwo));
    }

    function testPartlyScheduledReverts() external {
        useRound("partly-scheduled");
        Resource[] memory resources = new Resource[](2);
        resources[0] = governance("governance-one", sTimelockOne, DELAY_ONE);
        resources[1] = governance("governance-two", sTimelockTwo, DELAY_TWO);
        declare(resources);
        scheduleThroughScript();
        string memory record = vm.readFile(sRecordPath);
        bytes32 idOne = vm.parseJsonBytes32(record, ".operations[0].operationId");
        bytes32 idTwo = vm.parseJsonBytes32(record, ".operations[1].operationId");
        vm.prank(address(sSafe));
        sTimelockTwo.cancel(idTwo);

        vm.expectRevert(
            abi.encodeWithSelector(DeclaredStateBundleScript.OperationsPartlyScheduled.selector, idOne, idTwo)
        );
        sScript.run();
    }

    function testSafeNotProposerIsRefusedAtTheSchedule() external {
        useRound("not-proposer");
        TimelockController foreign =
            new TimelockController(DELAY_ONE, one(makeAddr("stranger")), one(address(0)), address(0));
        address[] memory proposers = one(sNewProposer);
        Resource[] memory resources = new Resource[](1);
        resources[0] = sTimelockKind.resource(
            "foreign",
            TimelockDeclaration({
                timelock: address(foreign),
                minDelay: DELAY_ONE,
                proposers: proposers,
                executors: one(address(0)),
                cancellers: new address[](0)
            })
        );
        bytes32 stateHash = declare(resources);
        PreStateCheck[] memory checks = new PreStateCheck[](3);
        checks[0] =
            observed(address(foreign), abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(DELAY_ONE));
        checks[1] = observed(
            address(foreign), abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, sNewProposer)), abi.encode(false)
        );
        checks[2] = observed(
            address(foreign), abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))), abi.encode(true)
        );
        SafeTx memory schedule = scheduleTx(foreign, expectedBatch(foreign, checks, stateHash), DELAY_ONE);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.CallNotAuthorisedByRootSafe.selector,
                1,
                address(foreign),
                schedule.data,
                abi.encodeWithSelector(
                    IAccessControl.AccessControlUnauthorizedAccount.selector, address(sSafe), PROPOSER_ROLE
                )
            )
        );
        sScript.run();
        assertFalse(foreign.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testDirectCallLeftAfterDirectCallsReverts() external {
        useRound("direct-after-direct");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockCallRecorder recorder = new MockCallRecorder();
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(0),
            target: address(recorder),
            data: "again",
            description: "again"
        });
        calls[1] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(sTimelockOne),
            target: address(recorder),
            data: "gated",
            description: "gated"
        });
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("always", "", calls);
        declare(resources);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.DirectCallAfterDirectCalls.selector, "always", address(recorder), "again"
            )
        );
        sScript.run();
        assertNoFiles();
    }

    function testResourceGatedByTwoTimelocksReverts() external {
        useRound("two-gates");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(sTimelockOne),
            target: address(sTimelockOne),
            data: "one",
            description: "one"
        });
        calls[1] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(sTimelockTwo),
            target: address(sTimelockTwo),
            data: "two",
            description: "two"
        });
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.resource("split", "", calls);
        declare(resources);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.ResourceGatedByTwoTimelocks.selector,
                "split",
                address(sTimelockOne),
                address(sTimelockTwo)
            )
        );
        sScript.run();
        assertNoFiles();
    }

    /// A timelock only `executor` may execute, its Safe proposing and cancelling.
    function restrictedTimelock(address executor) internal returns (TimelockController) {
        return new TimelockController(DELAY_ONE, one(address(sSafe)), one(executor), address(0));
    }

    function declaredTimelock(TimelockController timelock, address[] memory proposers, address[] memory executors)
        internal
        view
        returns (Resource memory)
    {
        return sTimelockKind.resource(
            "governance",
            TimelockDeclaration({
                timelock: address(timelock),
                minDelay: DELAY_ONE,
                proposers: proposers,
                executors: executors,
                cancellers: one(address(sSafe))
            })
        );
    }

    function declareOne(Resource memory resource) internal returns (bytes32) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = resource;
        return declare(resources);
    }

    function twoAccounts(address first, address second) internal pure returns (address[] memory) {
        address[] memory list = new address[](2);
        list[0] = first;
        list[1] = second;
        return list;
    }

    function testRestrictedExecutorExecutesAsTheDeclaredHolder() external {
        useRound("restricted-executor");
        address executor = makeAddr("executor");
        TimelockController timelock = restrictedTimelock(executor);
        declareOne(declaredTimelock(timelock, twoAccounts(address(sSafe), sNewProposer), one(executor)));

        sScript.run();

        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        assertTrue(timelock.isOperationDone(id));
        assertTrue(timelock.hasRole(PROPOSER_ROLE, sNewProposer));
        assertFalse(timelock.hasRole(EXECUTOR_ROLE, address(0)));
    }

    function testReadyRestrictedExecutorExecutesAsTheDeclaredHolder() external {
        useRound("ready-restricted-executor");
        address executor = makeAddr("executor");
        TimelockController timelock = restrictedTimelock(executor);
        declareOne(declaredTimelock(timelock, twoAccounts(address(sSafe), sNewProposer), one(executor)));
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        vm.warp(timelock.getTimestamp(id));

        assertEq(sScript.run(), id);

        assertTrue(timelock.isOperationDone(id));
        assertTrue(timelock.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testFirstDeclaredExecutorHoldingTheRoleExecutes() external {
        useRound("first-holding-executor");
        address holder = makeAddr("holder");
        address pending = makeAddr("pending");
        TimelockController timelock = restrictedTimelock(holder);
        declareOne(declaredTimelock(timelock, one(address(sSafe)), twoAccounts(pending, holder)));

        sScript.run();

        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        assertTrue(timelock.isOperationDone(id));
        assertTrue(timelock.hasRole(EXECUTOR_ROLE, pending));
    }

    function testNoDeclaredExecutorHoldingTheRoleFailsTheExecute() external {
        useRound("no-holding-executor");
        address pending = makeAddr("pending");
        TimelockController timelock = restrictedTimelock(makeAddr("undeclared"));
        bytes32 stateHash = declareOne(declaredTimelock(timelock, one(address(sSafe)), one(pending)));
        address t = address(timelock);
        PreStateCheck[] memory checks = new PreStateCheck[](4);
        checks[0] = observed(t, abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(DELAY_ONE));
        checks[1] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, address(sSafe))), abi.encode(true));
        checks[2] = observed(t, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, pending)), abi.encode(false));
        checks[3] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, address(sSafe))), abi.encode(true));
        address[] memory targets = twoAccounts(address(sChecker), t);
        bytes[] memory payloads = new bytes[](2);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (checks));
        payloads[1] = abi.encodeCall(IAccessControl.grantRole, (EXECUTOR_ROLE, pending));
        bytes32 id = timelock.hashOperationBatch(
            targets, new uint256[](2), payloads, bytes32(0), keccak256(abi.encode(stateHash, t))
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecuteFailed.selector,
                id,
                abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, pending, EXECUTOR_ROLE)
            )
        );
        sScript.run();
        assertNoFiles();
    }

    function testOpenExecutorAnywhereInTheDeclarationExecutesFromTheScript() external {
        useRound("open-executor-second");
        address pending = makeAddr("pending");
        declareOne(declaredTimelock(sTimelockOne, one(address(sSafe)), twoAccounts(pending, address(0))));

        sScript.run();

        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operations[0].operationId");
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(EXECUTOR_ROLE, pending));
    }

    function testEmptyDeclaredExecutorsReverts() external {
        useRound("empty-executors");
        declareOne(declaredTimelock(sTimelockOne, twoAccounts(address(sSafe), sNewProposer), new address[](0)));

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecutorsNotDeclared.selector, address(sTimelockOne)
            )
        );
        sScript.run();
        assertNoFiles();
    }

    function testGatingTimelockWithoutDeclarationReverts() external {
        useRound("undeclared-timelock");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(sTimelockOne),
            target: address(new MockCallRecorder()),
            data: "gated",
            description: "gated"
        });
        Resource[] memory resources = new Resource[](2);
        resources[0] = governance("governance-two", sTimelockTwo, DELAY_TWO);
        resources[1] = kind.resource("gated", "", calls);
        declare(resources);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecutorsNotDeclared.selector, address(sTimelockOne)
            )
        );
        sScript.run();
        assertNoFiles();
    }
}
