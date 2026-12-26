// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin-contracts-5.7.0/access/Ownable2Step.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Observation, ObservationForm, Resource, SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {
    IMigrationRegistryV5,
    MIGRATION_HEAD_GENESIS,
    Prerequisite
} from "../../../src/interface/IMigrationRegistryV5.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {
    TwoStepOwnerDeclaration,
    TwoStepOwnerResourceKind
} from "../../../src/concrete/kind/TwoStepOwnerResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibDeclaredStateBundle} from "../../../src/lib/LibDeclaredStateBundle.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {LibRootSafeReach} from "../../../src/lib/LibRootSafeReach.sol";
import {LibSafeTx, SafeTx} from "../../../src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "../../../src/lib/LibSafeTxBuilderJson.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockAccessControl} from "../../concrete/MockAccessControl.sol";
import {SubgraphSourceVm} from "../../concrete/SubgraphSourceVm.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockOwnable2StepBeacon} from "../../concrete/MockOwnable2StepBeacon.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";
import {LibSubgraphSnapshotFile} from "../../lib/LibSubgraphSnapshotFile.sol";

/// `DeclaredStateBundleScript.run()` over targets whose owner is a real
/// `TimelockController` a real Safe v1.4.1 proposes on, on a Base fork. The
/// timelock a call is scheduled on is declared in the state it is in.
contract DeclaredStateBundleScriptTimelockOwnedTargetsTest is Test {
    uint256 internal constant DELAY_ONE = 2 days;
    uint256 internal constant DELAY_TWO = 5 days;
    bytes32 internal constant MINTER_ROLE = keccak256("MINTER_ROLE");

    Safe internal sSafe;
    IPreStateChecker internal sChecker;
    IMigrationRegistryV5 internal sRegistry;
    OwnerResourceKind internal sOwnerKind;
    TwoStepOwnerResourceKind internal sTwoStepOwnerKind;
    BeaconImplementationResourceKind internal sBeaconKind;
    RoleSetResourceKind internal sRoleSetKind;
    TimelockResourceKind internal sTimelockKind;
    MockPlannedCallsResourceKind internal sMockKind;
    TimelockController internal sTimelockOne;
    TimelockController internal sTimelockTwo;
    ExampleTimelockBundleScript internal sScript;
    MockOwnable internal sSafeOwned;
    address internal sCurrent;
    address internal sDeclared;
    address internal sNext;
    address internal sStranger;
    string internal sBundlePath;
    string internal sRecordPath;
    string internal sExecutePath;
    string internal sSubgraphPath;
    Vm internal sSubgraph;

    /// `checks` guard the bundle and `direct` follow them; `batchChecks` guard
    /// the batch, whose calls are `payloads` on `targets`.
    struct Expected {
        PreStateCheck[] checks;
        SafeTx[] direct;
        PreStateCheck[] batchChecks;
        address[] targets;
        bytes[] payloads;
    }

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
        sTwoStepOwnerKind = new TwoStepOwnerResourceKind();
        sBeaconKind = new BeaconImplementationResourceKind();
        sRoleSetKind = new RoleSetResourceKind();
        sTimelockKind = new TimelockResourceKind();
        sMockKind = new MockPlannedCallsResourceKind();
        sTimelockOne = new TimelockController(DELAY_ONE, one(address(sSafe)), one(address(0)), address(0));
        sTimelockTwo = new TimelockController(DELAY_TWO, one(address(sSafe)), one(address(0)), address(0));
        sSafeOwned = new MockOwnable(address(sSafe));
        sCurrent = address(new MockImplementation());
        sDeclared = address(new MockImplementation());
        sNext = makeAddr("next");
        sStranger = makeAddr("stranger");
        sScript = new ExampleTimelockBundleScript(sSafe);
        bytes32 namespace = sScript.NAMESPACE();
        vm.startPrank(LibRegistryAuthority.ROOT_AUTHORITY);
        sRegistry.approveV5(namespace, address(sSafe));
        sRegistry.approveV5(namespace, address(sTimelockOne));
        sRegistry.approveV5(namespace, address(sTimelockTwo));
        vm.stopPrank();
        vm.createDir(sScript.BUNDLE_DIR(), true);
    }

    function usePathName(string memory pathName) internal {
        sScript.setPathName(pathName);
        string memory base = string.concat(sScript.BUNDLE_DIR(), "/", vm.toString(block.chainid), "-", pathName);
        sBundlePath = string.concat(base, ".json");
        sRecordPath = string.concat(base, ".record.json");
        sExecutePath = string.concat(base, ".execute.json");
        vm.writeFile(sBundlePath, "stale");
        vm.writeFile(sRecordPath, "stale");
        vm.writeFile(sExecutePath, "stale");
        sSubgraphPath = string.concat(base, ".subgraph.json");
        writeSubgraph(new address[](0), "");
        sScript.setSubgraph(sSubgraphPath);
        sSubgraph = Vm(address(new SubgraphSourceVm(sSubgraphPath)));
    }

    /// The subgraph at the current block, indexing both timelocks and `others`, holding `sets`.
    function writeSubgraph(address[] memory others, string memory sets) internal {
        string memory targets =
            string.concat("\"", vm.toString(address(sTimelockOne)), "\",\"", vm.toString(address(sTimelockTwo)), "\"");
        for (uint256 i = 0; i < others.length; i++) {
            targets = string.concat(targets, ",\"", vm.toString(others[i]), "\"");
        }
        vm.writeFile(
            sSubgraphPath,
            string.concat("{\"block\":", vm.toString(block.number), ",\"indexed\":[", targets, "],\"sets\":{", sets, "}}")
        );
    }

    /// The key of the set `roleSet` states for the holders of `role`.
    function holderSetKey(Resource memory roleSet, bytes32 role) internal view returns (bytes32) {
        Observation[] memory observations = sRoleSetKind.observe(roleSet.data);
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form != ObservationForm.SubgraphSet) continue;
            SubgraphSetQuery memory query = abi.decode(observations[i].data, (SubgraphSetQuery));
            if (vm.contains(query.filter, vm.toString(role))) return keccak256(observations[i].data);
        }
        revert("no set");
    }

    function holderHints(address holder) internal pure returns (bytes32[] memory) {
        bytes32[] memory hints = new bytes32[](1);
        hints[0] = bytes32(uint256(uint160(holder)));
        return hints;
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

    function one(bytes memory payload) internal pure returns (bytes[] memory) {
        bytes[] memory list = new bytes[](1);
        list[0] = payload;
        return list;
    }

    function one(Resource memory resource) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](1);
        list[0] = resource;
        return list;
    }

    function two(Resource memory a, Resource memory b) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function ownerOf(address target, address owner) internal view returns (Resource memory) {
        return sOwnerKind.resource("owned", OwnerDeclaration({target: target, owner: owner}));
    }

    function twoStepOwnerOf(address target, address owner) internal view returns (Resource memory) {
        return sTwoStepOwnerKind.resource("two-step", TwoStepOwnerDeclaration({target: target, owner: owner}));
    }

    function implementationOf(address beacon) internal view returns (Resource memory) {
        return sBeaconKind.resource(
            "beacon",
            BeaconImplementationDeclaration({
                beacon: beacon, beaconCodehash: beacon.codehash, implementation: sDeclared
            })
        );
    }

    function safeOwnedHandover() internal view returns (Resource memory) {
        return sOwnerKind.resource("safe-owned", OwnerDeclaration({target: address(sSafeOwned), owner: sNext}));
    }

    function mintersOf(address token) internal view returns (Resource memory) {
        return sRoleSetKind.resource(
            "token",
            RoleSetDeclaration({
                target: token,
                roleName: "MINTER_ROLE",
                role: MINTER_ROLE,
                adminRole: MockAccessControl(token).DEFAULT_ADMIN_ROLE(),
                members: one(sNext)
            })
        );
    }

    /// Declares `timelock` in the state `setUp` deploys it in.
    function governance(TimelockController timelock, uint256 delay) internal view returns (Resource memory) {
        return sTimelockKind.resource(
            "governance",
            TimelockDeclaration({
                timelock: address(timelock),
                codehash: address(timelock).codehash,
                minDelay: delay,
                proposers: one(address(sSafe)),
                executors: one(address(0)),
                cancellers: one(address(sSafe))
            })
        );
    }

    function behind(Resource memory timelock, Resource[] memory dependents) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](dependents.length + 1);
        list[0] = timelock;
        for (uint256 i = 0; i < dependents.length; i++) {
            list[i + 1] = dependents[i];
        }
        return list;
    }

    function declare(Resource[] memory resources) internal returns (Resource[] memory) {
        Resource[] memory declared = new Resource[](resources.length + 1);
        for (uint256 i = 0; i < resources.length; i++) {
            declared[i] = resources[i];
        }
        declared[resources.length] = sMockKind.declaringSafe("root safe", address(sSafe));
        sScript.setResources(declared);
        return declared;
    }

    function declaredState(Resource[] memory resources) internal view returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid, rootSafe: address(sSafe), resources: resources, dataSources: new DataSource[](0)
        });
    }

    function check(address target, bytes memory data, bool success, bytes memory returnData)
        internal
        pure
        returns (PreStateCheck[] memory)
    {
        PreStateCheck[] memory checks = new PreStateCheck[](1);
        checks[0] =
            PreStateCheck({target: target, data: data, expectedResultHash: keccak256(abi.encode(success, returnData))});
        return checks;
    }

    function ownerCheck(address target, address owner) internal pure returns (PreStateCheck[] memory) {
        return check(target, abi.encodeCall(Ownable.owner, ()), true, abi.encode(owner));
    }

    function twoStepChecks(address target, address owner, address pendingOwner)
        internal
        pure
        returns (PreStateCheck[] memory)
    {
        return concat(
            ownerCheck(target, owner),
            check(target, abi.encodeCall(Ownable2Step.pendingOwner, ()), true, abi.encode(pendingOwner))
        );
    }

    function beaconChecks(address beacon, address implementation, address owner)
        internal
        pure
        returns (PreStateCheck[] memory)
    {
        return concat(
            check(beacon, abi.encodeCall(UpgradeableBeacon.implementation, ()), true, abi.encode(implementation)),
            ownerCheck(beacon, owner)
        );
    }

    function governanceChecks(TimelockController timelock, uint256 delay)
        internal
        view
        returns (PreStateCheck[] memory)
    {
        address t = address(timelock);
        address safe = address(sSafe);
        return concat(
            concat(
                check(t, abi.encodeCall(TimelockController.getMinDelay, ()), true, abi.encode(delay)),
                check(
                    t, abi.encodeCall(IAccessControl.hasRole, (timelock.PROPOSER_ROLE(), safe)), true, abi.encode(true)
                )
            ),
            concat(
                check(
                    t,
                    abi.encodeCall(IAccessControl.hasRole, (timelock.EXECUTOR_ROLE(), address(0))),
                    true,
                    abi.encode(true)
                ),
                check(
                    t, abi.encodeCall(IAccessControl.hasRole, (timelock.CANCELLER_ROLE(), safe)), true, abi.encode(true)
                )
            )
        );
    }

    /// A plain `AccessControl` target none of whose declared members holds the
    /// role yet.
    function minterChecks(address token) internal view returns (PreStateCheck[] memory) {
        return concat(
            concat(
                concat(
                    check(
                        token,
                        abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId)),
                        true,
                        abi.encode(false)
                    ),
                    check(token, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (MINTER_ROLE)), false, "")
                ),
                concat(
                    check(token, abi.encodeCall(IAccessControl.hasRole, (MINTER_ROLE, sNext)), true, abi.encode(false)),
                    check(
                        token,
                        abi.encodeCall(IAccessControl.getRoleAdmin, (MINTER_ROLE)),
                        true,
                        abi.encode(IAccessControl(token).getRoleAdmin(MINTER_ROLE))
                    )
                )
            ),
            check(
                token,
                abi.encodeCall(
                    AccessControlEnumerable.getRoleMembers, (MockAccessControl(token).DEFAULT_ADMIN_ROLE())
                ),
                false,
                ""
            )
        );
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

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function handover(address owner) internal pure returns (bytes memory) {
        return abi.encodeCall(Ownable.transferOwnership, (owner));
    }

    function upgrade() internal view returns (bytes memory) {
        return abi.encodeCall(UpgradeableBeacon.upgradeTo, (sDeclared));
    }

    function expectedBatch(TimelockController timelock, Expected memory expected, bytes32 stateHash)
        internal
        view
        returns (ExpectedBatch memory)
    {
        address[] memory targets = new address[](expected.targets.length + 2);
        bytes[] memory payloads = new bytes[](expected.targets.length + 2);
        targets[0] = address(sChecker);
        payloads[0] = abi.encodeCall(IPreStateChecker.check, (expected.batchChecks));
        for (uint256 i = 0; i < expected.targets.length; i++) {
            targets[i + 1] = expected.targets[i];
            payloads[i + 1] = expected.payloads[i];
        }
        targets[expected.targets.length + 1] = address(sRegistry);
        payloads[expected.targets.length + 1] = recordData(stateHash);
        uint256[] memory values = new uint256[](targets.length);
        bytes32 salt = keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS));
        return ExpectedBatch({
            targets: targets,
            values: values,
            payloads: payloads,
            salt: salt,
            id: timelock.hashOperationBatch(targets, values, payloads, bytes32(0), salt)
        });
    }

    function recordData(bytes32 stateHash) internal view returns (bytes memory) {
        Prerequisite[] memory prerequisites = new Prerequisite[](1);
        prerequisites[0] = Prerequisite({
            writer: LibRegistryAuthority.ROOT_AUTHORITY,
            namespace: sScript.NAMESPACE(),
            migration: MIGRATION_HEAD_GENESIS
        });
        return abi.encodeCall(
            IMigrationRegistryV5.applyMigrationV5,
            (
                LibRegistryAuthority.ROOT_AUTHORITY,
                sScript.NAMESPACE(),
                keccak256(abi.encode(stateHash, MIGRATION_HEAD_GENESIS)),
                prerequisites,
                ""
            )
        );
    }

    function expectedTxs(
        TimelockController timelock,
        uint256 delay,
        Expected memory expected,
        ExpectedBatch memory batch
    ) internal view returns (SafeTx[] memory) {
        SafeTx[] memory txs = new SafeTx[](expected.direct.length + 2);
        txs[0] = callTx(address(sChecker), abi.encodeCall(IPreStateChecker.check, (expected.checks)));
        for (uint256 i = 0; i < expected.direct.length; i++) {
            txs[i + 1] = expected.direct[i];
        }
        txs[expected.direct.length + 1] = callTx(
            address(timelock),
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (batch.targets, batch.values, batch.payloads, bytes32(0), batch.salt, delay)
            )
        );
        return txs;
    }

    /// The run writes the guard, the direct calls and one `scheduleBatch` whose batch
    /// ends with the record, and its simulation executes the batch into the declaration.
    /// `timelock` is declared ahead of `resources`, its checks ahead of `expected`'s.
    function assertRunSchedulesOneBatch(
        TimelockController timelock,
        uint256 delay,
        Resource[] memory resources,
        Expected memory expected
    ) internal {
        resources = behind(governance(timelock, delay), resources);
        expected.checks = concat(governanceChecks(timelock, delay), expected.checks);
        expected.batchChecks = concat(governanceChecks(timelock, delay), expected.batchChecks);
        resources = declare(resources);
        bytes32 stateHash = keccak256(bytes(LibDeclaredState.expectedStateJson(declaredState(resources))));
        ExpectedBatch memory batch = expectedBatch(timelock, expected, stateHash);
        SafeTx[] memory txs = expectedTxs(timelock, delay, expected, batch);
        uint256 nonce = sSafe.nonce();
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(sSafe, txs, nonce);

        assertEq(sScript.run(), expectedHash);

        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(sBundlePath), address(sSafe), txs);
        string memory record = vm.readFile(sRecordPath);
        assertEq(vm.parseJsonBytes32(record, ".bundleHash"), expectedHash);
        assertEq(vm.parseJsonAddress(record, ".operation.timelock"), address(timelock));
        assertEq(vm.parseJsonBytes32(record, ".operation.salt"), batch.salt);
        assertEq(vm.parseJsonBytes32(record, ".operation.operationId"), batch.id);
        assertFalse(vm.exists(sExecutePath));
        assertEq(sSafe.nonce(), nonce + 1);
        assertTrue(timelock.isOperationDone(batch.id));
        assertEq(
            LibDeclaredState.plan(
                    sSubgraph,
                    declaredState(resources),
                    LibDeclaredStateBundle.recordAtHead(sScript.NAMESPACE(), stateHash)
                ).calls.length,
            0
        );
    }

    /// `resource` plans one call the timelock makes; with `besideDirect` it is
    /// declared after a handover the root Safe makes itself.
    function assertTimelockOwnedCall(
        Resource memory resource,
        PreStateCheck[] memory checks,
        address target,
        bytes memory payload,
        bool besideDirect
    ) internal {
        Expected memory expected;
        expected.targets = one(target);
        expected.payloads = one(payload);
        if (besideDirect) {
            expected.checks = concat(ownerCheck(address(sSafeOwned), address(sSafe)), checks);
            expected.direct = new SafeTx[](1);
            expected.direct[0] = callTx(address(sSafeOwned), handover(sNext));
            expected.batchChecks = concat(ownerCheck(address(sSafeOwned), sNext), checks);
            assertRunSchedulesOneBatch(sTimelockOne, DELAY_ONE, two(safeOwnedHandover(), resource), expected);
            assertEq(sSafeOwned.owner(), sNext);
        } else {
            expected.checks = checks;
            expected.batchChecks = checks;
            assertRunSchedulesOneBatch(sTimelockOne, DELAY_ONE, one(resource), expected);
            assertEq(sSafeOwned.owner(), address(sSafe));
        }
    }

    function assertBeaconUpgrade(bool besideDirect) internal {
        UpgradeableBeacon beacon = new UpgradeableBeacon(sCurrent, address(sTimelockOne));
        assertTimelockOwnedCall(
            implementationOf(address(beacon)),
            beaconChecks(address(beacon), sCurrent, address(sTimelockOne)),
            address(beacon),
            upgrade(),
            besideDirect
        );
        assertEq(beacon.implementation(), sDeclared);
        assertEq(beacon.owner(), address(sTimelockOne));
    }

    function assertOneStepHandover(bool besideDirect) internal {
        MockOwnable owned = new MockOwnable(address(sTimelockOne));
        assertTimelockOwnedCall(
            ownerOf(address(owned), sStranger),
            ownerCheck(address(owned), address(sTimelockOne)),
            address(owned),
            handover(sStranger),
            besideDirect
        );
        assertEq(owned.owner(), sStranger);
    }

    function assertTwoStepHandover(bool besideDirect) internal {
        MockOwnable2StepBeacon owned = new MockOwnable2StepBeacon(sCurrent, address(sTimelockOne));
        assertTimelockOwnedCall(
            twoStepOwnerOf(address(owned), sStranger),
            twoStepChecks(address(owned), address(sTimelockOne), address(0)),
            address(owned),
            handover(sStranger),
            besideDirect
        );
        assertEq(owned.owner(), address(sTimelockOne));
        assertEq(owned.pendingOwner(), sStranger);
    }

    function testTimelockOwnedBeaconUpgradeIsScheduledOnItsOwner() external {
        usePathName("beacon-upgrade");
        assertBeaconUpgrade(false);
    }

    function testTimelockOwnedOneStepTransferIsScheduledOnItsOwner() external {
        usePathName("one-step-transfer");
        assertOneStepHandover(false);
    }

    function testTimelockOwnedTwoStepTransferIsScheduledOnItsOwner() external {
        usePathName("two-step-transfer");
        assertTwoStepHandover(false);
    }

    function testTimelockOwnedBeaconUpgradeBesideADirectSafeChange() external {
        usePathName("beacon-upgrade-beside-direct");
        assertBeaconUpgrade(true);
    }

    function testTimelockOwnedOneStepTransferBesideADirectSafeChange() external {
        usePathName("one-step-transfer-beside-direct");
        assertOneStepHandover(true);
    }

    function testTimelockOwnedTwoStepTransferBesideADirectSafeChange() external {
        usePathName("two-step-transfer-beside-direct");
        assertTwoStepHandover(true);
    }

    function testBeaconDeclaredBackUnderTheSafeUpgradesBeforeItsTransferInOneBatch() external {
        usePathName("beacon-back-under-safe");
        UpgradeableBeacon beacon = new UpgradeableBeacon(sCurrent, address(sTimelockOne));
        Expected memory expected;
        expected.checks = concat(
            ownerCheck(address(beacon), address(sTimelockOne)),
            beaconChecks(address(beacon), sCurrent, address(sTimelockOne))
        );
        expected.batchChecks = expected.checks;
        expected.targets = new address[](2);
        expected.targets[0] = address(beacon);
        expected.targets[1] = address(beacon);
        expected.payloads = new bytes[](2);
        expected.payloads[0] = upgrade();
        expected.payloads[1] = handover(address(sSafe));

        assertRunSchedulesOneBatch(
            sTimelockOne,
            DELAY_ONE,
            two(ownerOf(address(beacon), address(sSafe)), implementationOf(address(beacon))),
            expected
        );

        assertEq(beacon.implementation(), sDeclared);
        assertEq(beacon.owner(), address(sSafe));
    }

    function testRoleGrantAdministeredByTheTimelockIsCarriedByTheBeaconUpgradeBatch() external {
        usePathName("role-grant-beside-beacon-upgrade");
        MockAccessControl token = new MockAccessControl(address(sTimelockOne));
        bytes32 adminRole = token.getRoleAdmin(MINTER_ROLE);
        assertTrue(token.hasRole(adminRole, address(sTimelockOne)));
        assertFalse(token.hasRole(adminRole, address(sSafe)));
        writeSubgraph(
            one(address(token)),
            LibSubgraphSnapshotFile.set(
                address(token),
                holderSetKey(mintersOf(address(token)), token.DEFAULT_ADMIN_ROLE()),
                holderHints(address(sTimelockOne))
            )
        );
        UpgradeableBeacon beacon = new UpgradeableBeacon(sCurrent, address(sTimelockOne));
        Expected memory expected;
        expected.checks =
            concat(minterChecks(address(token)), beaconChecks(address(beacon), sCurrent, address(sTimelockOne)));
        expected.batchChecks = expected.checks;
        expected.targets = new address[](2);
        expected.targets[0] = address(token);
        expected.targets[1] = address(beacon);
        expected.payloads = new bytes[](2);
        expected.payloads[0] = abi.encodeCall(IAccessControl.grantRole, (MINTER_ROLE, sNext));
        expected.payloads[1] = upgrade();

        assertRunSchedulesOneBatch(
            sTimelockOne, DELAY_ONE, two(mintersOf(address(token)), implementationOf(address(beacon))), expected
        );

        assertTrue(token.hasRole(MINTER_ROLE, sNext));
        assertEq(beacon.implementation(), sDeclared);
    }

    function assertRunRefusesAndWritesNothing(Resource[] memory resources, bytes memory refusal) internal {
        declare(resources);
        uint256 nonce = sSafe.nonce();

        vm.expectRevert(refusal);
        sScript.run();

        assertNoFiles();
        assertEq(sSafe.nonce(), nonce);
    }

    function testBeaconUpgradeBehindAnUndeclaredTimelockRefusesAndWritesNothing() external {
        usePathName("undeclared-timelock-beacon-upgrade");
        UpgradeableBeacon beacon = new UpgradeableBeacon(sCurrent, address(sTimelockOne));
        assertRunRefusesAndWritesNothing(
            one(implementationOf(address(beacon))),
            abi.encodeWithSelector(
                LibDeclaredState.TimelockNotDeclared.selector, address(sTimelockOne), address(beacon)
            )
        );
        assertEq(beacon.implementation(), sCurrent);
        assertEq(beacon.owner(), address(sTimelockOne));
    }

    function testStrangerOwnedBeaconRefusesAndWritesNothing() external {
        usePathName("stranger-owned-beacon");
        UpgradeableBeacon beacon = new UpgradeableBeacon(sCurrent, sStranger);
        assertRunRefusesAndWritesNothing(
            one(implementationOf(address(beacon))),
            abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(beacon), sStranger)
        );
        assertEq(beacon.implementation(), sCurrent);
    }

    function testTargetOwnedByATimelockTheSafeDoesNotProposeOnRefusesAndWritesNothing() external {
        usePathName("unproposed-timelock-owned");
        address timelock = address(new TimelockController(DELAY_ONE, one(sStranger), one(address(0)), address(0)));
        MockOwnable owned = new MockOwnable(timelock);
        assertRunRefusesAndWritesNothing(
            one(ownerOf(address(owned), sNext)),
            abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, address(owned), timelock)
        );
        assertEq(owned.owner(), timelock);
    }

    function testTargetsOwnedByTwoTimelocksRefuseAndWriteNothing() external {
        usePathName("two-timelocks");
        MockOwnable ownedOne = new MockOwnable(address(sTimelockOne));
        MockOwnable ownedTwo = new MockOwnable(address(sTimelockTwo));
        assertRunRefusesAndWritesNothing(
            behind(
                governance(sTimelockOne, DELAY_ONE),
                behind(
                    governance(sTimelockTwo, DELAY_TWO),
                    two(ownerOf(address(ownedOne), sNext), ownerOf(address(ownedTwo), sNext))
                )
            ),
            abi.encodeWithSelector(
                LibDeclaredStateBundle.PlanSpansTwoTimelocks.selector, address(sTimelockOne), address(sTimelockTwo)
            )
        );
        assertEq(ownedOne.owner(), address(sTimelockOne));
        assertEq(ownedTwo.owner(), address(sTimelockTwo));
    }

    /// The timelock's transfer leaves the Safe pending owner, and its accept
    /// cannot be in the round that schedules the transfer.
    function testTimelockOwnedTwoStepTargetDeclaredToTheSafeRefusesAndWritesNothing() external {
        usePathName("two-step-back-under-safe");
        MockOwnable2StepBeacon owned = new MockOwnable2StepBeacon(sCurrent, address(sTimelockOne));
        assertRunRefusesAndWritesNothing(
            two(governance(sTimelockOne, DELAY_ONE), twoStepOwnerOf(address(owned), address(sSafe))),
            abi.encodeWithSelector(DeclaredStateBundleScript.ReplanNotEmpty.selector, 1)
        );
        assertEq(owned.owner(), address(sTimelockOne));
        assertEq(owned.pendingOwner(), address(0));
    }
}
