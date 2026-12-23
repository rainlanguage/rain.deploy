// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Observation, ObservationForm, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibEdge} from "../../../src/lib/LibEdge.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MockSenderGatedRecorder} from "../../concrete/MockSenderGatedRecorder.sol";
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
    IPreStateChecker internal sChecker;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    TimelockResourceKind internal sTimelockKind;
    MockPlannedCallsResourceKind internal sMockKind;
    TimelockController internal sTimelockOne;
    TimelockController internal sTimelockTwo;
    MockOwnable internal sOwned;
    ExampleTimelockBundleScript internal sScript;
    address internal sNext;
    address internal sNewProposer;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;
    string internal sSubgraphPath;

    function setUp() public {
        vm.createSelectFork(LibRainDeploy.BASE);
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        sSafe = LibForkSafe.deploy(owners, 2);
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/PreStateChecker.sol/PreStateChecker.json"));
        }
        assertEq(
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.codehash,
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH
        );
        sChecker = IPreStateChecker(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS);
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        sRegistry = IMigrationRegistryV5(LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS);
        sOwnerKind = new OwnerResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sTimelockOne = new TimelockController(DELAY_ONE, one(address(sSafe)), one(address(0)), address(0));
        sTimelockTwo = new TimelockController(DELAY_TWO, one(address(sSafe)), one(address(0)), address(0));
        sOwned = new MockOwnable(address(sSafe));
        sNext = makeAddr("next");
        sNewProposer = makeAddr("newProposer");
        sScript = new ExampleTimelockBundleScript(sSafe);
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function usePathName(string memory pathName) internal {
        sScript.setPathName(pathName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        sSubgraphPath = string.concat(base, ".subgraph.json");
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        vm.writeFile(sExecutePath, "stale");
        sScript.setSubgraph(sSubgraphPath);
        writeSubgraph(twoAccounts(address(sTimelockOne), address(sTimelockTwo)), new bytes32[](0));
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    /// The key of the set request the kind states for `sTimelockOne`.
    function pendingSetKey() internal view returns (bytes32) {
        Observation[] memory observations = sTimelockKind.observe(governance("", sTimelockOne, DELAY_ONE).data);
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) return keccak256(observations[i].data);
        }
        revert("no set");
    }

    /// The subgraph at the fork block, indexing `indexedTargets`, with `pending` as `sTimelockOne`'s pending set.
    function writeSubgraph(address[] memory indexedTargets, bytes32[] memory pending) internal {
        string memory targets = "";
        for (uint256 i = 0; i < indexedTargets.length; i++) {
            targets = string.concat(targets, i == 0 ? "\"" : ",\"", vm.toString(indexedTargets[i]), "\"");
        }
        string memory hints = "";
        for (uint256 i = 0; i < pending.length; i++) {
            hints = string.concat(hints, i == 0 ? "\"" : ",\"", vm.toString(pending[i]), "\"");
        }
        vm.writeFile(
            sSubgraphPath,
            string.concat(
                "{\"block\":",
                vm.toString(block.number),
                ",\"indexed\":[",
                targets,
                "],\"sets\":{\"",
                vm.toString(address(sTimelockOne)),
                "\":{\"",
                vm.toString(pendingSetKey()),
                "\":[",
                hints,
                "]}}}"
            )
        );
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
                codehash: address(timelock).codehash,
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
        Resource[] memory declared = new Resource[](resources.length + 1);
        for (uint256 i = 0; i < resources.length; i++) {
            declared[i] = resources[i];
        }
        declared[resources.length] = sMockKind.declaringSafe("root safe", address(sSafe));
        sScript.setResources(declared);
        return keccak256(
            bytes(
                LibDeclaredState.expectedStateJson(
                    DeclaredState({
                        chainId: block.chainid,
                        rootSafe: address(sSafe),
                        resources: declared,
                        dataSources: new DataSource[](0)
                    })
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

    /// The batch's guard sees the whole declaration with the direct calls
    /// already applied.
    function governanceAndVaultBatchChecks() internal view returns (PreStateCheck[] memory) {
        return concat(governanceChecks(sTimelockOne, DELAY_ONE), single(vaultCheck(sNext)));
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
        bytes32 salt = stateHash;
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
        usePathName("unset");
        bytes32 stateHash = governanceAndVault();
        ExpectedBatch memory batch = expectedBatch(sTimelockOne, governanceAndVaultBatchChecks(), stateHash);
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
        assertEq(vm.parseJsonAddress(record, ".operation.timelock"), address(sTimelockOne));
        assertEq(vm.parseJsonBytes32(record, ".operation.salt"), batch.salt);
        assertEq(vm.parseJsonBytes32(record, ".operation.operationId"), batch.id);
        assertEq(vm.parseJsonKeys(record, ".operation").length, 3);
        assertFalse(vm.exists(sExecutePath));

        assertEq(sSafe.nonce(), nonce + 1);
        assertTrue(sTimelockOne.isOperationDone(batch.id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
        assertEq(sOwned.owner(), sNext);
    }

    function testWaitingKeepsTheScheduledIdAndWritesNothing() external {
        usePathName("waiting");
        bytes32 stateHash = governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertEq(id, expectedBatch(sTimelockOne, governanceAndVaultBatchChecks(), stateHash).id);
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
        usePathName("ready");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");

        assertEq(sScript.run(), id);

        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        string memory executes = vm.readFile(sExecutePath);
        assertEq(vm.parseJsonUint(executes, ".chainId"), block.chainid);
        assertEq(vm.parseJsonAddress(executes, ".to"), address(sTimelockOne));
        assertEq(vm.parseJsonString(executes, ".value"), "0");
        assertEq(vm.parseJsonBytes32(executes, ".operationId"), id);
        assertEq(vm.parseJsonKeys(executes, "$").length, 6);
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testExecuteJsonDataExecutesTheOperationFromAnyone() external {
        usePathName("execute-data");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        bytes memory data = vm.parseJsonBytes(vm.readFile(sExecutePath), ".data");

        vm.prank(makeAddr("anyone"));
        (bool success, bytes memory reason) = address(sTimelockOne).call(data);
        assertEq(reason, "");
        assertTrue(success);
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function testDoneWithDriftReverts() external {
        usePathName("done-drift");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        sScript.run();
        vm.prank(address(sTimelockOne));
        sTimelockOne.revokeRole(PROPOSER_ROLE, sNewProposer);

        vm.expectRevert(abi.encodeWithSelector(DeclaredStateBundleScript.OperationDoneButPlanNotEmpty.selector, id));
        sScript.run();
    }

    function vaultBackToNext() internal view returns (PlannedCall[] memory) {
        PlannedCall[] memory direct = new PlannedCall[](1);
        direct[0] = PlannedCall({
            timelock: address(0),
            target: address(sOwned),
            data: abi.encodeCall(Ownable.transferOwnership, (sNext)),
            description: string.concat("transfer ownership of vault to ", Strings.toHexString(sNext)),
            uses: LibEdge.one(LibEdge.controls(address(sSafe), address(sOwned), LibEdge.OWNER)),
            creates: LibEdge.one(LibEdge.controls(sNext, address(sOwned), LibEdge.OWNER)),
            destroys: LibEdge.one(LibEdge.controls(address(sSafe), address(sOwned), LibEdge.OWNER))
        });
        return direct;
    }

    function testDirectCallsWhileWaitingRevertNamingThem() external {
        usePathName("direct-while-waiting");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertFalse(sTimelockOne.isOperationReady(id));
        vm.prank(sNext);
        sOwned.transferOwnership(address(sSafe));
        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.DirectCallsWhileOperationScheduled.selector, id, vaultBackToNext()
            )
        );
        sScript.run();
    }

    function testDirectCallsWhileReadyRevertNamingThem() external {
        usePathName("direct-while-ready");
        governanceAndVault();
        scheduleThroughScript();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        vm.warp(sTimelockOne.getTimestamp(id));
        vm.prank(sNext);
        sOwned.transferOwnership(address(sSafe));

        assertTrue(sTimelockOne.isOperationReady(id));

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.DirectCallsWhileOperationScheduled.selector, id, vaultBackToNext()
            )
        );
        sScript.run();
    }

    function assertTxEq(SafeTx memory actual, SafeTx memory expected) internal pure {
        assertEq(actual.to, expected.to);
        assertEq(actual.value, expected.value);
        assertEq(actual.data, expected.data);
        assertEq(uint8(actual.operation), uint8(expected.operation));
    }

    /// The declaration changes while the generator's operation is waiting: the
    /// bundle cancels it, a stray under the new salt, before scheduling the new batch.
    function testChangedDeclarationCancelsTheStrayOperationBeforeTheSchedule() external {
        usePathName("stray-cancel");
        bytes32 strayHash = governanceAndVault();
        scheduleThroughScript();
        bytes32 strayId = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertTrue(sTimelockOne.isOperationPending(strayId));
        Resource[] memory resources = new Resource[](1);
        resources[0] = governance("governance", sTimelockOne, DELAY_ONE);
        bytes32 stateHash = declare(resources);
        ExpectedBatch memory batch = expectedBatch(sTimelockOne, governanceChecks(sTimelockOne, DELAY_ONE), stateHash);
        assertTrue(batch.id != strayId);
        bytes32[] memory pending = new bytes32[](2);
        pending[0] = strayId;
        pending[1] = strayHash;
        writeSubgraph(twoAccounts(address(sTimelockOne), address(sTimelockTwo)), pending);

        SafeTx[] memory txs = sScript.bundle();

        assertEq(txs.length, 4);
        assertTxEq(txs[0], callTx(address(sChecker), batch.payloads[0]));
        assertTxEq(txs[1], callTx(address(sTimelockOne), abi.encodeCall(TimelockController.cancel, (strayId))));
        assertTxEq(txs[2], scheduleTx(sTimelockOne, batch, DELAY_ONE));
        assertEq(txs[3].to, address(sRegistry));
        assertEq(bytes4(txs[3].data), IMigrationRegistryV5.applyMigrationV5.selector);

        LibSafeFork.executeBundle(vm, sSafe, txs);

        assertFalse(sTimelockOne.isOperation(strayId));
        assertTrue(sTimelockOne.isOperationPending(batch.id));
    }

    function testPlanSpanningTwoTimelocksRevertsAndLeavesNoFiles() external {
        usePathName("two-timelocks");
        Resource[] memory resources = new Resource[](3);
        resources[0] = governance("governance-one", sTimelockOne, DELAY_ONE);
        resources[1] = governance("governance-two", sTimelockTwo, DELAY_TWO);
        resources[2] = vault();
        declare(resources);
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.PlanSpansTwoTimelocks.selector, address(sTimelockOne), address(sTimelockTwo)
            )
        );
        sScript.run();

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertEq(sOwned.owner(), address(sSafe));
    }

    function testSafeNotProposerIsRefusedAtTheSchedule() external {
        usePathName("not-proposer");
        TimelockController foreign =
            new TimelockController(DELAY_ONE, one(makeAddr("stranger")), one(address(0)), address(0));
        writeSubgraph(one(address(foreign)), new bytes32[](0));
        address[] memory proposers = one(sNewProposer);
        Resource[] memory resources = new Resource[](1);
        resources[0] = sTimelockKind.resource(
            "foreign",
            TimelockDeclaration({
                timelock: address(foreign),
                codehash: address(foreign).codehash,
                minDelay: DELAY_ONE,
                proposers: proposers,
                executors: one(address(0)),
                cancellers: new address[](0)
            })
        );
        declare(resources);
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(bytes("GS013"));
        sScript.run();
        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
        assertFalse(foreign.hasRole(PROPOSER_ROLE, sNewProposer));
    }

    function mockCall(address timelock, address target, bytes memory data) internal pure returns (PlannedCall memory) {
        return PlannedCall({
            timelock: timelock,
            target: target,
            data: data,
            description: string(data),
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
    }

    function mockResource(MockPlannedCallsResourceKind kind, string memory label, PlannedCall memory call)
        internal
        view
        returns (Resource memory)
    {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = call;
        return kind.resource(label, "", calls);
    }

    function deployedTimelockOne() internal view returns (Resource memory) {
        return declaredTimelock(sTimelockOne, one(address(sSafe)), one(address(0)));
    }

    /// The guard of a declaration whose only observations are `deployedTimelockOne()`'s.
    function deployedTimelockOneGuard() internal view returns (bytes memory) {
        address t = address(sTimelockOne);
        PreStateCheck[] memory checks = new PreStateCheck[](4);
        checks[0] = observed(t, abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(DELAY_ONE));
        checks[1] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, address(sSafe))), abi.encode(true));
        checks[2] = observed(t, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))), abi.encode(true));
        checks[3] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, address(sSafe))), abi.encode(true));
        return abi.encodeCall(IPreStateChecker.check, (checks));
    }

    /// The batch of `timelock`: `deployedTimelockOneGuard()`, then `calls` to their targets.
    function mockBatch(TimelockController timelock, address[] memory targets, bytes[] memory calls, bytes32 stateHash)
        internal
        view
        returns (ExpectedBatch memory)
    {
        address[] memory batchTargets = new address[](targets.length + 1);
        bytes[] memory payloads = new bytes[](targets.length + 1);
        batchTargets[0] = address(sChecker);
        payloads[0] = deployedTimelockOneGuard();
        for (uint256 i = 0; i < targets.length; i++) {
            batchTargets[i + 1] = targets[i];
            payloads[i + 1] = calls[i];
        }
        uint256[] memory values = new uint256[](batchTargets.length);
        bytes32 salt = stateHash;
        return ExpectedBatch({
            targets: batchTargets,
            values: values,
            payloads: payloads,
            salt: salt,
            id: timelock.hashOperationBatch(batchTargets, values, payloads, bytes32(0), salt)
        });
    }

    function assertTxs(SafeTx[] memory actual, SafeTx[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(actual[i].to, expected[i].to);
            assertEq(actual[i].value, expected[i].value);
            assertEq(actual[i].data, expected[i].data);
            assertEq(uint256(actual[i].operation), uint256(expected[i].operation));
        }
    }

    function executeBatch(TimelockController timelock, ExpectedBatch memory batch) internal {
        vm.warp(timelock.getTimestamp(batch.id));
        vm.prank(makeAddr("anyone"));
        timelock.executeBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt);
    }

    function testDependentCallInTheResourceJoinsItsTimelockBatchAfterTheGatedCall() external {
        usePathName("dependent-in-resource");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockSenderGatedRecorder recorder = new MockSenderGatedRecorder(address(sTimelockOne));
        PlannedCall[] memory calls = new PlannedCall[](2);
        calls[0] = mockCall(address(0), address(recorder), "again");
        calls[1] = mockCall(address(sTimelockOne), address(recorder), "gated");
        calls[0].uses = LibEdge.one(LibEdge.initialised(address(recorder)));
        calls[1].creates = LibEdge.one(LibEdge.initialised(address(recorder)));
        Resource[] memory resources = new Resource[](2);
        resources[0] = deployedTimelockOne();
        resources[1] = kind.resource("always", "", calls);
        bytes32 stateHash = declare(resources);
        address[] memory targets = twoAccounts(address(recorder), address(recorder));
        bytes[] memory payloads = new bytes[](2);
        payloads[0] = "gated";
        payloads[1] = "again";
        ExpectedBatch memory batch = mockBatch(sTimelockOne, targets, payloads, stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), deployedTimelockOneGuard());
        expected[1] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[2] = recordTx(stateHash);

        SafeTx[] memory txs = sScript.bundle();

        assertTxs(txs, expected);
        LibSafeFork.executeBundle(vm, sSafe, txs);
        executeBatch(sTimelockOne, batch);
        assertEq(recorder.callCount(), 2);
        assertEq(recorder.calls(0).data, "gated");
        assertEq(recorder.calls(1).data, "again");
    }

    function testDependentResourceJoinsTheBatchAfterTheTimelockedCalls() external {
        usePathName("dependent-resource");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockSenderGatedRecorder recorder = new MockSenderGatedRecorder(address(sTimelockOne));
        Resource[] memory resources = new Resource[](3);
        PlannedCall memory dependent = mockCall(address(0), address(recorder), "dependent");
        dependent.uses = LibEdge.one(LibEdge.initialised(address(recorder)));
        PlannedCall memory gated = mockCall(address(sTimelockOne), address(recorder), "one");
        gated.creates = LibEdge.one(LibEdge.initialised(address(recorder)));
        resources[0] = deployedTimelockOne();
        resources[1] = mockResource(kind, "dependent", dependent);
        resources[2] = mockResource(kind, "one", gated);
        bytes32 stateHash = declare(resources);
        bytes[] memory payloads = new bytes[](2);
        payloads[0] = "one";
        payloads[1] = "dependent";
        ExpectedBatch memory batch =
            mockBatch(sTimelockOne, twoAccounts(address(recorder), address(recorder)), payloads, stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), deployedTimelockOneGuard());
        expected[1] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[2] = recordTx(stateHash);

        SafeTx[] memory txs = sScript.bundle();

        assertTxs(txs, expected);
        LibSafeFork.executeBundle(vm, sSafe, txs);
        executeBatch(sTimelockOne, batch);
        assertEq(recorder.callCount(), 2);
        assertEq(recorder.calls(0).data, "one");
        assertEq(recorder.calls(1).data, "dependent");
    }

    function testDependentCallTheTimelockCannotMakeFailsTheSimulatedExecute() external {
        usePathName("dependent-unauthorised");
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        MockSenderGatedRecorder gated = new MockSenderGatedRecorder(address(sTimelockOne));
        MockSenderGatedRecorder stranger = new MockSenderGatedRecorder(makeAddr("stranger"));
        Resource[] memory resources = new Resource[](3);
        resources[0] = deployedTimelockOne();
        resources[1] = mockResource(kind, "one", mockCall(address(sTimelockOne), address(gated), "one"));
        resources[2] = mockResource(kind, "orphan", mockCall(address(0), address(stranger), "orphan"));
        bytes32 stateHash = declare(resources);
        bytes[] memory payloads = new bytes[](2);
        payloads[0] = "one";
        payloads[1] = "orphan";
        ExpectedBatch memory batch =
            mockBatch(sTimelockOne, twoAccounts(address(gated), address(stranger)), payloads, stateHash);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeclaredStateBundleScript.TimelockExecuteFailed.selector,
                batch.id,
                abi.encodeWithSelector(MockSenderGatedRecorder.SenderRefused.selector, address(sTimelockOne))
            )
        );
        sScript.run();
        assertNoFiles();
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
                codehash: address(timelock).codehash,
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

    function testOpenExecutorAnywhereInTheDeclarationExecutesFromTheScript() external {
        usePathName("open-executor-second");
        address pending = makeAddr("pending");
        declareOne(declaredTimelock(sTimelockOne, one(address(sSafe)), twoAccounts(pending, address(0))));

        sScript.run();

        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(sTimelockOne.hasRole(EXECUTOR_ROLE, pending));
    }

    function testClosedExecutorDeclarationReverts() external {
        usePathName("closed-executor");
        declareOne(declaredTimelock(sTimelockOne, one(address(sSafe)), one(makeAddr("executor"))));

        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "governance", "executor not open")
        );
        sScript.run();
    }
}
