// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibSafeFork} from "../../../src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockAccessControl} from "../../concrete/MockAccessControl.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockOwnableWhileOtherOwnedBy} from "../../concrete/MockOwnableWhileOtherOwnedBy.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

/// `DeclaredStateBundleScript.run()` over plans whose calls name no timelock:
/// a call the root Safe cannot make goes through the one declared
/// `TimelockController` that can make it. Real Safe v1.4.1 and real
/// OpenZeppelin `TimelockController`s on a Base fork; every declared timelock
/// already matches its declaration, so it plans no call of its own.
contract DeclaredStateBundleScriptDeclaredGateTest is Test {
    uint256 internal constant DELAY_ONE = 2 days;
    uint256 internal constant DELAY_TWO = 5 days;
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");
    bytes32 internal constant MINTER_ROLE = keccak256("MINTER_ROLE");

    Safe internal sSafe;
    IPreStateChecker internal sChecker;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    RoleSetResourceKind internal sRoleSetKind;
    TimelockResourceKind internal sTimelockKind;
    TimelockController internal sTimelockOne;
    TimelockController internal sTimelockTwo;
    ExampleTimelockBundleScript internal sScript;
    address internal sNext;
    address internal sStranger;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;

    struct ExpectedBatch {
        address[] targets;
        uint256[] values;
        bytes[] payloads;
        bytes32 salt;
        bytes32 id;
    }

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
        sRoleSetKind = new RoleSetResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sTimelockOne = new TimelockController(DELAY_ONE, one(address(sSafe)), one(address(0)), address(0));
        sTimelockTwo = new TimelockController(DELAY_TWO, one(address(sSafe)), one(address(0)), address(0));
        sNext = makeAddr("next");
        sStranger = makeAddr("stranger");
        sScript = new ExampleTimelockBundleScript(sSafe);
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function usePathName(string memory pathName) internal {
        sScript.setPathName(pathName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        writeStaleFiles();
    }

    function writeStaleFiles() internal {
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        vm.writeFile(sExecutePath, "stale");
    }

    function assertNoFiles() internal view {
        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        assertFalse(vm.exists(sExecutePath));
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
        return sTimelockKind.resource(
            label,
            TimelockDeclaration({
                timelock: address(timelock),
                minDelay: delay,
                proposers: one(address(sSafe)),
                executors: one(address(0)),
                cancellers: one(address(sSafe))
            })
        );
    }

    function owned(string memory label, Ownable target) internal view returns (Resource memory) {
        return sOwnerKind.resource(label, OwnerDeclaration({target: address(target), owner: sNext}));
    }

    function minters(MockAccessControl target) internal view returns (Resource memory) {
        return sRoleSetKind.resource(
            "token",
            RoleSetDeclaration({
                target: address(target), roleName: "MINTER_ROLE", role: MINTER_ROLE, members: one(sNext)
            })
        );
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

    function two(Resource memory a, Resource memory b) internal pure returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](2);
        resources[0] = a;
        resources[1] = b;
        return resources;
    }

    function three(Resource memory a, Resource memory b, Resource memory c) internal pure returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](3);
        resources[0] = a;
        resources[1] = b;
        resources[2] = c;
        return resources;
    }

    function four(Resource memory a, Resource memory b, Resource memory c, Resource memory d)
        internal
        pure
        returns (Resource[] memory)
    {
        Resource[] memory resources = new Resource[](4);
        resources[0] = a;
        resources[1] = b;
        resources[2] = c;
        resources[3] = d;
        return resources;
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
        PreStateCheck[] memory checks = new PreStateCheck[](4);
        checks[0] = observed(t, abi.encodeCall(TimelockController.getMinDelay, ()), abi.encode(delay));
        checks[1] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, address(sSafe))), abi.encode(true));
        checks[2] = observed(t, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))), abi.encode(true));
        checks[3] =
            observed(t, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, address(sSafe))), abi.encode(true));
        return checks;
    }

    function ownerCheck(Ownable target, address owner) internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] = observed(address(target), abi.encodeCall(Ownable.owner, ()), abi.encode(owner));
        return checks;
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

    function guard(PreStateCheck[] memory checks) internal pure returns (bytes memory) {
        return abi.encodeCall(IPreStateChecker.check, (checks));
    }

    function handover() internal view returns (bytes memory) {
        return abi.encodeCall(Ownable.transferOwnership, (sNext));
    }

    function safeNotOwner() internal view returns (bytes memory) {
        return abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(sSafe));
    }

    function refused(uint256 index, address target, bytes memory data, bytes memory reason)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodeWithSelector(
            LibDeclaredStateBundle.CallNotAuthorisedByRootSafe.selector, index, target, data, reason
        );
    }

    /// The guard over `checks`, then a handover of each of `targets`.
    function handoverBatch(
        TimelockController timelock,
        PreStateCheck[] memory checks,
        address[] memory targets,
        bytes32 stateHash
    ) internal view returns (ExpectedBatch memory) {
        address[] memory batchTargets = new address[](targets.length + 1);
        bytes[] memory payloads = new bytes[](targets.length + 1);
        batchTargets[0] = address(sChecker);
        payloads[0] = guard(checks);
        for (uint256 i = 0; i < targets.length; i++) {
            batchTargets[i + 1] = targets[i];
            payloads[i + 1] = handover();
        }
        uint256[] memory values = new uint256[](batchTargets.length);
        return ExpectedBatch({
            targets: batchTargets,
            values: values,
            payloads: payloads,
            salt: stateHash,
            id: timelock.hashOperationBatch(batchTargets, values, payloads, bytes32(0), stateHash)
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

    /// Run the script, then roll the chain back and apply the bundle it wrote
    /// from the Safe: only what the Safe signs has happened.
    function signEmittedBundle() internal returns (SafeTx[] memory) {
        uint256 snapshot = vm.snapshotState();
        sScript.run();
        vm.revertToState(snapshot);
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(sBundlePath));
        LibSafeFork.executeBundle(vm, sSafe, txs);
        return txs;
    }

    function executeBatch(TimelockController timelock, ExpectedBatch memory batch) internal {
        vm.warp(timelock.getTimestamp(batch.id));
        vm.prank(makeAddr("anyone"));
        timelock.executeBatch(batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt);
    }

    function assertRunWritesExactly(SafeTx[] memory expected) internal {
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, expected, nonce);
        assertEq(sScript.run(), expectedHash);
        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), expected);
        assertEq(vm.parseJsonBytes32(vm.readFile(sRecordPath), ".bundleHash"), expectedHash);
        assertFalse(vm.exists(sExecutePath));
        assertEq(sSafe.nonce(), nonce + 1);
    }

    function assertRecordedOperation(TimelockController timelock, ExpectedBatch memory batch) internal view {
        string memory record = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonAddress(record, ".operation.timelock"), address(timelock));
        assertEq(vm.parseJsonBytes32(record, ".operation.salt"), batch.salt);
        assertEq(vm.parseJsonBytes32(record, ".operation.operationId"), batch.id);
    }

    function testOwnerChangeOnlyTheDeclaredTimelockCanMakeIsScheduledNotCalledDirect() external {
        usePathName("gate-owner-change");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        bytes32 stateHash = declare(two(governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault)));
        PreStateCheck[] memory checks =
            concat(governanceChecks(sTimelockOne, DELAY_ONE), ownerCheck(vault, address(sTimelockOne)));
        ExpectedBatch memory batch = handoverBatch(sTimelockOne, checks, one(address(vault)), stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), guard(checks));
        expected[1] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[2] = recordTx(stateHash);
        uint256 snapshot = vm.snapshotState();

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockOne, batch);
        assertTrue(sTimelockOne.isOperationDone(batch.id));
        assertEq(vault.owner(), sNext);

        vm.revertToState(snapshot);
        LibSafeFork.executeBundle(vm, sSafe, expected);
        assertEq(vault.owner(), address(sTimelockOne));
        assertTrue(sTimelockOne.isOperationPending(batch.id));
        assertFalse(sTimelockOne.isOperationReady(batch.id));

        executeBatch(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
        assertEq(sScript.bundle().length, 0);
    }

    function testRoleGrantWhereTheDeclaredTimelockIsAdminIsScheduledNotCalledDirect() external {
        usePathName("gate-role-grant");
        MockAccessControl token = new MockAccessControl(address(sTimelockOne));
        declare(two(governance("governance", sTimelockOne, DELAY_ONE), minters(token)));

        SafeTx[] memory txs = signEmittedBundle();

        assertEq(txs.length, 3);
        assertEq(txs[0].to, address(sChecker));
        assertEq(txs[1].to, address(sTimelockOne));
        assertEq(bytes4(txs[1].data), TimelockController.scheduleBatch.selector);
        assertEq(txs[2].to, address(sRegistry));
        assertFalse(token.hasRole(MINTER_ROLE, sNext));
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertEq(vm.parseJsonAddress(vm.readFile(sRecordPath), ".operation.timelock"), address(sTimelockOne));
        assertTrue(sTimelockOne.isOperationPending(id));

        vm.warp(sTimelockOne.getTimestamp(id));
        assertEq(sScript.run(), id);

        assertTrue(sTimelockOne.isOperationDone(id));
        assertTrue(token.hasRole(MINTER_ROLE, sNext));
        assertEq(sScript.bundle().length, 0);
    }

    function testDirectCallSitsBesideTheScheduleAndTheDeferredCallInsideTheBatch() external {
        usePathName("gate-direct-and-deferred");
        MockOwnable direct = new MockOwnable(address(sSafe));
        MockOwnable deferred = new MockOwnable(address(sTimelockOne));
        bytes32 stateHash = declare(
            three(
                governance("governance", sTimelockOne, DELAY_ONE), owned("direct", direct), owned("deferred", deferred)
            )
        );
        PreStateCheck[] memory governed = governanceChecks(sTimelockOne, DELAY_ONE);
        PreStateCheck[] memory deferredCheck = ownerCheck(deferred, address(sTimelockOne));
        ExpectedBatch memory batch = handoverBatch(
            sTimelockOne,
            concat(concat(governed, ownerCheck(direct, sNext)), deferredCheck),
            one(address(deferred)),
            stateHash
        );
        SafeTx[] memory expected = new SafeTx[](4);
        expected[0] = callTx(
            address(sChecker), guard(concat(concat(governed, ownerCheck(direct, address(sSafe))), deferredCheck))
        );
        expected[1] = callTx(address(direct), handover());
        expected[2] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[3] = recordTx(stateHash);
        uint256 snapshot = vm.snapshotState();

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockOne, batch);
        assertEq(direct.owner(), sNext);
        assertEq(deferred.owner(), sNext);

        vm.revertToState(snapshot);
        LibSafeFork.executeBundle(vm, sSafe, expected);
        assertEq(direct.owner(), sNext);
        assertEq(deferred.owner(), address(sTimelockOne));
        executeBatch(sTimelockOne, batch);
        assertEq(deferred.owner(), sNext);
        assertEq(sScript.bundle().length, 0);
    }

    function testPlanTheSafeMakesWholeSchedulesNothingOnTheDeclaredTimelock() external {
        usePathName("gate-safe-makes-whole");
        MockOwnable vault = new MockOwnable(address(sSafe));
        bytes32 stateHash = declare(two(governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault)));
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(
            address(sChecker),
            guard(concat(governanceChecks(sTimelockOne, DELAY_ONE), ownerCheck(vault, address(sSafe))))
        );
        expected[1] = callTx(address(vault), handover());
        expected[2] = recordTx(stateHash);

        assertRunWritesExactly(expected);

        assertEq(vault.owner(), sNext);
    }

    function testCallNoOneCanMakeWithNoTimelockDeclaredIsRefusedAtItsPlanIndex() external {
        usePathName("gate-none-declared");
        MockOwnable direct = new MockOwnable(address(sSafe));
        MockOwnable foreign = new MockOwnable(sStranger);
        declare(two(owned("direct", direct), owned("foreign", foreign)));
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(refused(1, address(foreign), handover(), safeNotOwner()));
        sScript.run();

        assertNoFiles();
        assertEq(direct.owner(), address(sSafe));
        assertEq(foreign.owner(), sStranger);
        assertEq(sSafe.nonce(), nonce);
    }

    function testCallTheDeclaredTimelockCannotMakeEitherIsRefusedWithTheSafeRevertData() external {
        usePathName("gate-timelock-unable");
        MockOwnable foreign = new MockOwnable(sStranger);
        declare(two(governance("governance", sTimelockOne, DELAY_ONE), owned("foreign", foreign)));
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(refused(0, address(foreign), handover(), safeNotOwner()));
        sScript.run();

        assertNoFiles();
        assertEq(foreign.owner(), sStranger);
        assertEq(sSafe.nonce(), nonce);
    }

    function testRefusalNamesTheSecondDeferredCallWhenTheTimelockMakesOnlyTheFirst() external {
        usePathName("gate-second-unmade");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        MockOwnableWhileOtherOwnedBy foreign = new MockOwnableWhileOtherOwnedBy(sStranger, vault, sNext);
        declare(
            three(governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault), owned("foreign", foreign))
        );

        vm.expectRevert(
            refused(
                1,
                address(foreign),
                handover(),
                abi.encodeWithSelector(MockOwnableWhileOtherOwnedBy.OtherOwnedBy.selector, address(sTimelockOne))
            )
        );
        sScript.run();

        assertNoFiles();
        assertEq(vault.owner(), address(sTimelockOne));
        assertEq(foreign.owner(), sStranger);
    }

    function testRefusalNamesTheFurthestDeferredCallAnyDeclaredTimelockReached() external {
        usePathName("gate-furthest-unmade");
        MockOwnable vault = new MockOwnable(address(sTimelockTwo));
        MockOwnable foreign = new MockOwnable(sStranger);
        Resource memory first = governance("one", sTimelockOne, DELAY_ONE);
        Resource memory second = governance("two", sTimelockTwo, DELAY_TWO);
        bytes memory refusal = refused(1, address(foreign), handover(), safeNotOwner());

        declare(four(first, second, owned("vault", vault), owned("foreign", foreign)));
        vm.expectRevert(refusal);
        sScript.run();

        declare(four(second, first, owned("vault", vault), owned("foreign", foreign)));
        vm.expectRevert(refusal);
        sScript.run();

        assertNoFiles();
    }

    function testTwoDeclaredTimelocksBothAbleAreRefusedInDeclarationOrder() external {
        usePathName("gate-two-able");
        MockAccessControl token = new MockAccessControl(address(sTimelockOne));
        bytes32 adminRole = token.DEFAULT_ADMIN_ROLE();
        vm.prank(address(sTimelockOne));
        token.grantRole(adminRole, address(sTimelockTwo));
        Resource memory first = governance("one", sTimelockOne, DELAY_ONE);
        Resource memory second = governance("two", sTimelockTwo, DELAY_TWO);

        declare(three(first, second, minters(token)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.PlanAuthorisedByTwoGates.selector, address(sTimelockOne), address(sTimelockTwo)
            )
        );
        sScript.run();

        declare(three(second, first, minters(token)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredStateBundle.PlanAuthorisedByTwoGates.selector, address(sTimelockTwo), address(sTimelockOne)
            )
        );
        sScript.run();

        assertNoFiles();
        assertFalse(token.hasRole(MINTER_ROLE, sNext));
    }

    function testTheOneAbleOfTwoDeclaredTimelocksCarriesTheSchedule() external {
        usePathName("gate-one-of-two-able");
        MockOwnable vault = new MockOwnable(address(sTimelockTwo));
        bytes32 stateHash = declare(
            three(
                governance("one", sTimelockOne, DELAY_ONE),
                governance("two", sTimelockTwo, DELAY_TWO),
                owned("vault", vault)
            )
        );
        PreStateCheck[] memory checks = concat(
            concat(governanceChecks(sTimelockOne, DELAY_ONE), governanceChecks(sTimelockTwo, DELAY_TWO)),
            ownerCheck(vault, address(sTimelockTwo))
        );
        ExpectedBatch memory batch = handoverBatch(sTimelockTwo, checks, one(address(vault)), stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), guard(checks));
        expected[1] = scheduleTx(sTimelockTwo, batch, DELAY_TWO);
        expected[2] = recordTx(stateHash);

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockTwo, batch);
        assertTrue(sTimelockTwo.isOperationDone(batch.id));
        assertEq(vault.owner(), sNext);
    }

    function testOneTimelockDeclaredByTwoResourcesIsOneCandidate() external {
        usePathName("gate-declared-twice");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        bytes32 stateHash = declare(
            three(
                governance("one", sTimelockOne, DELAY_ONE),
                governance("again", sTimelockOne, DELAY_ONE),
                owned("vault", vault)
            )
        );
        PreStateCheck[] memory checks = concat(
            concat(governanceChecks(sTimelockOne, DELAY_ONE), governanceChecks(sTimelockOne, DELAY_ONE)),
            ownerCheck(vault, address(sTimelockOne))
        );
        ExpectedBatch memory batch = handoverBatch(sTimelockOne, checks, one(address(vault)), stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), guard(checks));
        expected[1] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[2] = recordTx(stateHash);

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
    }

    function testDeferredCallThatNeedsAnEarlierDeferredCallIsScheduledAfterIt() external {
        usePathName("gate-deferred-after-deferred");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        MockOwnableWhileOtherOwnedBy dependent = new MockOwnableWhileOtherOwnedBy(address(sTimelockOne), vault, sNext);
        bytes32 stateHash = declare(
            three(
                governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault), owned("dependent", dependent)
            )
        );
        PreStateCheck[] memory checks = concat(
            concat(governanceChecks(sTimelockOne, DELAY_ONE), ownerCheck(vault, address(sTimelockOne))),
            ownerCheck(dependent, address(sTimelockOne))
        );
        address[] memory targets = new address[](2);
        targets[0] = address(vault);
        targets[1] = address(dependent);
        ExpectedBatch memory batch = handoverBatch(sTimelockOne, checks, targets, stateHash);
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(address(sChecker), guard(checks));
        expected[1] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[2] = recordTx(stateHash);
        uint256 snapshot = vm.snapshotState();

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
        assertEq(dependent.owner(), sNext);

        vm.revertToState(snapshot);
        LibSafeFork.executeBundle(vm, sSafe, expected);
        executeBatch(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
        assertEq(dependent.owner(), sNext);
    }

    function testDirectCallADeferredCallWouldBreakIsStillMadeDirect() external {
        usePathName("gate-direct-before-deferred");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        MockOwnableWhileOtherOwnedBy direct =
            new MockOwnableWhileOtherOwnedBy(address(sSafe), vault, address(sTimelockOne));
        bytes32 stateHash = declare(
            three(governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault), owned("direct", direct))
        );
        PreStateCheck[] memory before =
            concat(governanceChecks(sTimelockOne, DELAY_ONE), ownerCheck(vault, address(sTimelockOne)));
        ExpectedBatch memory batch =
            handoverBatch(sTimelockOne, concat(before, ownerCheck(direct, sNext)), one(address(vault)), stateHash);
        SafeTx[] memory expected = new SafeTx[](4);
        expected[0] = callTx(address(sChecker), guard(concat(before, ownerCheck(direct, address(sSafe)))));
        expected[1] = callTx(address(direct), handover());
        expected[2] = scheduleTx(sTimelockOne, batch, DELAY_ONE);
        expected[3] = recordTx(stateHash);
        uint256 snapshot = vm.snapshotState();

        assertRunWritesExactly(expected);

        assertRecordedOperation(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
        assertEq(direct.owner(), sNext);

        vm.revertToState(snapshot);
        LibSafeFork.executeBundle(vm, sSafe, expected);
        assertEq(direct.owner(), sNext);
        assertEq(vault.owner(), address(sTimelockOne));
        executeBatch(sTimelockOne, batch);
        assertEq(vault.owner(), sNext);
    }

    function testRunWhilePendingWritesNothingThenTheExecuteWhenReadyThenPlansNothing() external {
        usePathName("gate-pending-ready-done");
        MockOwnable vault = new MockOwnable(address(sTimelockOne));
        declare(two(governance("governance", sTimelockOne, DELAY_ONE), owned("vault", vault)));
        signEmittedBundle();
        bytes32 id = vm.parseJsonBytes32(vm.readFile(sRecordPath), ".operation.operationId");
        assertTrue(sTimelockOne.isOperationPending(id));
        writeStaleFiles();
        uint256 nonce = sSafe.nonce();

        assertEq(sScript.run(), bytes32(0));

        assertNoFiles();
        assertTrue(sTimelockOne.isOperationPending(id));
        assertEq(vault.owner(), address(sTimelockOne));

        vm.warp(sTimelockOne.getTimestamp(id));
        writeStaleFiles();

        assertEq(sScript.run(), id);

        assertFalse(vm.exists(sBundlePath));
        assertFalse(vm.exists(sRecordPath));
        string memory executes = vm.readFile(sExecutePath);
        assertEq(vm.parseJsonAddress(executes, ".to"), address(sTimelockOne));
        assertEq(vm.parseJsonBytes32(executes, ".operationId"), id);
        assertTrue(sTimelockOne.isOperationDone(id));
        assertEq(vault.owner(), sNext);

        writeStaleFiles();

        assertEq(sScript.run(), bytes32(0));

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
    }
}
