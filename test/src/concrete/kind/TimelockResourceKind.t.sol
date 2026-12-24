// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {SubgraphSetQuery} from "../../../../src/interface/IResourceKind.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibTimelockController} from "../../../../src/lib/LibTimelockController.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../../src/concrete/kind/TimelockResourceKind.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";
import {SubgraphSourceVm} from "../../../concrete/SubgraphSourceVm.sol";

contract TimelockResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant SAFE = address(0x5AFE);
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB2);
    uint256 internal constant DELAY = 2 days;
    address internal constant TEXT_TIMELOCK = 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed;
    bytes32 internal constant LEADING_ZERO_HASH = 0x000000000000000000000000000000000000000000000000000000000000c0de;
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");

    TimelockResourceKind internal kind;
    TimelockController internal timelock;

    function setUp() public {
        kind = new TimelockResourceKind();
        timelock = new TimelockController(DELAY, one(SAFE), one(address(0)), address(0));
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function two(address first, address second) internal pure returns (address[] memory) {
        address[] memory list = new address[](2);
        list[0] = first;
        list[1] = second;
        return list;
    }

    function declaration(
        address timelockAddress,
        bytes32 codehash,
        uint256 minDelay,
        address[] memory proposers,
        address[] memory executors,
        address[] memory cancellers
    ) internal pure returns (TimelockDeclaration memory) {
        return TimelockDeclaration({
            timelock: timelockAddress,
            codehash: codehash,
            minDelay: minDelay,
            proposers: proposers,
            executors: executors,
            cancellers: cancellers
        });
    }

    /// Declares the code hash of the timelock `setUp` deploys.
    function declaration(
        address timelockAddress,
        uint256 minDelay,
        address[] memory proposers,
        address[] memory executors,
        address[] memory cancellers
    ) internal view returns (TimelockDeclaration memory) {
        return declaration(timelockAddress, address(timelock).codehash, minDelay, proposers, executors, cancellers);
    }

    /// The deployed state: the Safe proposes and, through the constructor, cancels.
    function inState() internal view returns (bytes memory) {
        return abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(address(0)), one(SAFE)));
    }

    /// The chain reads, with `pending` as the subgraph's `[id, salt]` hints.
    function observed(bytes memory declared, bytes32[] memory pending)
        internal
        view
        returns (ObservationResult[] memory)
    {
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        Observation memory set = kind.observe(declared)[results.length - 1];
        results[results.length - 1] = ObservationResult({
            form: set.form, target: set.target, data: set.data, success: true, returnData: abi.encode(pending)
        });
        return results;
    }

    function planPending(bytes memory declared, bytes32[] memory pending) internal view returns (PlannedCall[] memory) {
        return kind.plan(SAFE, STATE_HASH, "governance", declared, new bytes[](0), observed(declared, pending));
    }

    function planObserved(bytes memory declared) internal view returns (PlannedCall[] memory) {
        return planPending(declared, new bytes32[](0));
    }

    /// Schedules from the Safe, the constructor's proposer, and returns the operation id.
    function scheduleFromSafe(bytes32 salt) internal returns (bytes32) {
        vm.prank(SAFE);
        timelock.schedule(address(0xCAFE), 0, hex"", bytes32(0), salt, DELAY);
        return timelock.hashOperation(address(0xCAFE), 0, hex"", bytes32(0), salt);
    }

    function hint(bytes32 id, bytes32 salt) internal pure returns (bytes32[] memory) {
        bytes32[] memory pending = new bytes32[](2);
        pending[0] = id;
        pending[1] = salt;
        return pending;
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        TimelockDeclaration memory declared =
            declaration(address(timelock), DELAY, one(SAFE), one(address(0)), one(SAFE));
        Resource memory resource = kind.resource("governance", declared);
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "governance");
        assertEq(resource.data, abi.encode(declared));
    }

    function testNameIsTimelock() external view {
        assertEq(kind.name(), "timelock");
    }

    function testDeclaresTheDeclarationsTimelockAndNoSafe(TimelockDeclaration memory policy) external view {
        Declared memory declared = kind.declares(abi.encode(policy));
        assertEq(declared.timelock, policy.timelock);
        assertEq(declared.safe, address(0));
    }

    function testObserveIsMinDelayThenHasRolePerMemberProposersExecutorsCancellers() external view {
        Observation[] memory observations =
            kind.observe(abi.encode(declaration(address(timelock), DELAY, two(A, B), one(address(0)), one(SAFE))));
        assertEq(observations.length, 6);
        for (uint256 i = 0; i < observations.length; i++) {
            assertEq(observations[i].target, address(timelock));
        }
        for (uint256 i = 0; i < 5; i++) {
            assertEq(uint256(observations[i].form), uint256(ObservationForm.StaticCall));
        }
        assertEq(observations[0].data, abi.encodeCall(TimelockController.getMinDelay, ()));
        assertEq(observations[1].data, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, A)));
        assertEq(observations[2].data, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, B)));
        assertEq(observations[3].data, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))));
        assertEq(observations[4].data, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, SAFE)));
        assertEq(uint256(observations[5].form), uint256(ObservationForm.SubgraphSet));
        assertEq(observations[5].data, pendingSetQuery(address(timelock)));
    }

    function pendingSetQuery(address timelockAddress) internal pure returns (bytes memory) {
        string[] memory fields = new string[](2);
        fields[0] = "operationId";
        fields[1] = "salt";
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "",
                collection: "timelockOperations",
                filter: string.concat("contract: \"", Strings.toHexString(timelockAddress), "\""),
                fields: fields,
                onDataSource: true
            })
        );
    }

    function testObserveNoMembersIsMinDelayThenPendingSet() external view {
        Observation[] memory observations = kind.observe(
            abi.encode(declaration(address(timelock), DELAY, new address[](0), new address[](0), new address[](0)))
        );
        assertEq(observations.length, 2);
        assertEq(observations[0].data, abi.encodeCall(TimelockController.getMinDelay, ()));
        assertEq(uint256(observations[1].form), uint256(ObservationForm.SubgraphSet));
        assertEq(observations[1].target, address(timelock));
        assertEq(observations[1].data, pendingSetQuery(address(timelock)));
    }

    function testPlanPendingStrayPlansDirectCancelFromRootSafe() external {
        bytes32 salt = keccak256("other state");
        bytes32 id = scheduleFromSafe(salt);
        PlannedCall[] memory calls = planPending(inState(), hint(id, salt));
        assertEq(calls.length, 1);
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, address(timelock));
        assertEq(calls[0].data, abi.encodeCall(TimelockController.cancel, (id)));
        assertEq(calls[0].description, string.concat("cancel stray operation ", vm.toString(id), " on governance"));
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(SAFE, address(timelock), CANCELLER_ROLE)));
        assertEq(calls[0].creates.length, 0);
        assertEq(calls[0].destroys.length, 0);
    }

    function testPlanStrayCancelsFollowRoleAndDelayChanges() external {
        bytes32 salt = keccak256("other state");
        bytes32 id = scheduleFromSafe(salt);
        bytes memory declared =
            abi.encode(declaration(address(timelock), 3 days, one(SAFE), one(address(0)), one(SAFE)));
        PlannedCall[] memory calls = planPending(declared, hint(id, salt));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(TimelockController.updateDelay, (3 days)));
        assertEq(calls[1].data, abi.encodeCall(TimelockController.cancel, (id)));
    }

    function testPlanOwnSaltOperationKept() external {
        bytes32 id = scheduleFromSafe(STATE_HASH);
        assertTrue(timelock.isOperationPending(id));
        assertEq(planPending(inState(), hint(id, STATE_HASH)).length, 0);
    }

    function testPlanNoLongerPendingHintSkipped() external {
        bytes32 salt = keccak256("other state");
        bytes32 id = scheduleFromSafe(salt);
        vm.prank(SAFE);
        timelock.cancel(id);
        assertFalse(timelock.isOperationPending(id));
        assertEq(planPending(inState(), hint(id, salt)).length, 0);
    }

    function testPlanNeverScheduledHintSkipped() external view {
        assertEq(planPending(inState(), hint(keccak256("unknown"), keccak256("other state"))).length, 0);
    }

    function testPlanUnpairedPendingHintsRefuse(uint8 pairs) external {
        bytes32[] memory pending = new bytes32[](uint256(pairs) * 2 + 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                TimelockResourceKind.UnpairedPendingHints.selector, address(timelock), pending.length
            )
        );
        this.externalPlanPending(inState(), pending);
    }

    function externalPlanPending(bytes memory declared, bytes32[] memory pending)
        external
        view
        returns (PlannedCall[] memory)
    {
        return planPending(declared, pending);
    }

    function testPlanRepeatedStrayHintCancelsOnce() external {
        bytes32 salt = keccak256("other state");
        bytes32 id = scheduleFromSafe(salt);
        bytes32[] memory pending = new bytes32[](4);
        pending[0] = id;
        pending[1] = salt;
        pending[2] = id;
        pending[3] = salt;
        PlannedCall[] memory calls = planPending(inState(), pending);
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(TimelockController.cancel, (id)));
    }

    function testPlanFailedPendingSetRefuses() external {
        bytes memory declared = inState();
        Vm unavailable = Vm(address(new SubgraphSourceVm("")));
        ObservationResult[] memory results =
            LibDeclaredState.observe(unavailable, new DataSource[](0), kind.observe(declared));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(timelock),
                pendingSetQuery(address(timelock)),
                abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, address(timelock))
            )
        );
        kind.plan(SAFE, STATE_HASH, "governance", declared, new bytes[](0), results);
    }

    function testStrayCancelFromRootSafeConvergesToNoCalls() external {
        bytes32 salt = keccak256("other state");
        bytes32 id = scheduleFromSafe(salt);
        bytes32 own = scheduleFromSafe(STATE_HASH);
        bytes32[] memory pending = new bytes32[](4);
        pending[0] = id;
        pending[1] = salt;
        pending[2] = own;
        pending[3] = STATE_HASH;
        PlannedCall[] memory calls = planPending(inState(), pending);
        assertEq(calls.length, 1);
        vm.prank(SAFE);
        (bool success, bytes memory reason) = calls[0].target.call(calls[0].data);
        assertEq(reason, "");
        assertTrue(success);
        assertFalse(timelock.isOperation(id));
        assertTrue(timelock.isOperationPending(own));
        assertEq(planPending(inState(), pending).length, 0);
    }

    function testPlanInStatePlansNoCalls() external view {
        assertEq(planObserved(inState()).length, 0);
    }

    function testPlanOpenExecutorHeldPlansNoCalls() external view {
        assertTrue(timelock.hasRole(EXECUTOR_ROLE, address(0)));
        bytes memory declared =
            abi.encode(declaration(address(timelock), DELAY, new address[](0), one(address(0)), new address[](0)));
        assertEq(planObserved(declared).length, 0);
    }

    function testPlanOpenExecutorMissingPlansGrantToZero() external {
        TimelockController closed = new TimelockController(DELAY, one(SAFE), one(SAFE), address(0));
        bytes memory declared =
            abi.encode(declaration(address(closed), DELAY, new address[](0), one(address(0)), new address[](0)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (EXECUTOR_ROLE, address(0))));
        assertEq(
            calls[0].description, "grant EXECUTOR_ROLE on governance to 0x0000000000000000000000000000000000000000"
        );
    }

    function testPlanMissingMembersPlansTimelockedGrantsInDeclarationOrder() external view {
        bytes memory declared =
            abi.encode(declaration(address(timelock), DELAY, two(SAFE, B), two(address(0), A), two(SAFE, A)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 3);
        bytes[3] memory data = [
            abi.encodeCall(IAccessControl.grantRole, (PROPOSER_ROLE, B)),
            abi.encodeCall(IAccessControl.grantRole, (EXECUTOR_ROLE, A)),
            abi.encodeCall(IAccessControl.grantRole, (CANCELLER_ROLE, A))
        ];
        string[3] memory descriptions = [
            "grant PROPOSER_ROLE on governance to 0x00000000000000000000000000000000000000b2",
            "grant EXECUTOR_ROLE on governance to 0x00000000000000000000000000000000000000a1",
            "grant CANCELLER_ROLE on governance to 0x00000000000000000000000000000000000000a1"
        ];
        bytes32[3] memory created = [
            LibEdge.controls(B, address(timelock), PROPOSER_ROLE),
            LibEdge.controls(A, address(timelock), EXECUTOR_ROLE),
            LibEdge.controls(A, address(timelock), CANCELLER_ROLE)
        ];
        for (uint256 i = 0; i < 3; i++) {
            assertEq(calls[i].timelock, address(timelock));
            assertEq(calls[i].target, address(timelock));
            assertEq(calls[i].data, data[i]);
            assertEq(calls[i].description, descriptions[i]);
            assertEq(calls[i].uses.length, 0);
            assertEq(calls[i].creates, LibEdge.one(created[i]));
            assertEq(calls[i].destroys.length, 0);
        }
    }

    function testPlanDelayChangePlansTimelockedUpdateDelayLast() external view {
        bytes memory declared =
            abi.encode(declaration(address(timelock), 3 days, two(SAFE, A), one(address(0)), one(SAFE)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (PROPOSER_ROLE, A)));
        assertEq(calls[1].timelock, address(timelock));
        assertEq(calls[1].target, address(timelock));
        assertEq(calls[1].data, abi.encodeCall(TimelockController.updateDelay, (3 days)));
        assertEq(calls[1].description, "set minDelay on governance to 259200");
        assertEq(calls[1].uses.length, 0);
        assertEq(calls[1].creates.length, 0);
        assertEq(calls[1].destroys.length, 0);
    }

    function testPlannedCallsExecutedByTheTimelockConvergeToNoCalls() external {
        bytes memory declared =
            abi.encode(declaration(address(timelock), 1 days, two(SAFE, A), two(address(0), B), two(SAFE, B)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 4);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(address(timelock));
            (bool success, bytes memory reason) = calls[i].target.call(calls[i].data);
            assertEq(reason, "");
            assertTrue(success);
        }
        assertEq(planObserved(declared).length, 0);
    }

    function testPlannedCallsRefusedFromTheSafe() external {
        bytes memory declared =
            abi.encode(declaration(address(timelock), 1 days, one(SAFE), one(address(0)), one(SAFE)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 1);
        vm.prank(SAFE);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertFalse(success);
    }

    function testPlanNeverRevokesUndeclaredHolder() external view {
        bytes memory declared =
            abi.encode(declaration(address(timelock), DELAY, new address[](0), new address[](0), new address[](0)));
        assertEq(planObserved(declared).length, 0);
    }

    function testPlanRevertingObservationRaisesObservationRevertedForMinDelay() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        bytes memory declared =
            abi.encode(declaration(address(reverting), DELAY, one(SAFE), one(address(0)), one(SAFE)));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(TimelockController.getMinDelay, ()),
                hex"c0ffee"
            )
        );
        kind.plan(SAFE, STATE_HASH, "governance", declared, new bytes[](0), results);
    }

    function testPlanObservationRevertedCarriesTheRevertingRoleResult() external {
        bytes memory declared = inState();
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declared));
        results[2] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: address(0xBAD),
            data: hex"0102",
            success: false,
            returnData: hex"0304"
        });
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, address(0xBAD), hex"0102", hex"0304")
        );
        kind.plan(SAFE, STATE_HASH, "governance", declared, new bytes[](0), results);
    }

    function testCheckRefusesZeroTimelock() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(0), DELAY, one(SAFE), one(address(0)), one(SAFE)))),
            "zero timelock"
        );
    }

    function testCheckRefusesZeroProposer() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(address(0)), one(address(0)), one(SAFE)))),
            "zero address outside executors"
        );
    }

    function testCheckRefusesZeroCanceller() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(address(0)), one(address(0))))),
            "zero address outside executors"
        );
    }

    function testCheckAcceptsZeroExecutor() external view {
        assertEq(kind.check(inState()), "");
    }

    function testCheckRefusesExecutorsWithoutZero() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(A, B), one(SAFE)))),
            "executor not open"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), new address[](0), one(SAFE)))),
            "executor not open"
        );
    }

    function testCheckRefusesZeroTimelockBeforeClosedExecutors() external view {
        assertEq(kind.check(abi.encode(declaration(address(0), DELAY, one(SAFE), one(A), one(SAFE)))), "zero timelock");
    }

    function testCheckRefusesDuplicateWithinRole() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, two(A, A), one(address(0)), one(SAFE)))),
            "duplicate member"
        );
        assertEq(
            kind.check(
                abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(address(0), address(0)), one(SAFE)))
            ),
            "duplicate member"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(address(0)), two(SAFE, SAFE)))),
            "duplicate member"
        );
    }

    function testCheckAcceptsSameAccountAcrossRoles() external view {
        assertEq(kind.check(abi.encode(declaration(address(timelock), DELAY, one(A), two(A, address(0)), one(A)))), "");
    }

    function testCheckRefusesZeroTimelockBeforeMembers() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(0), DELAY, two(A, A), one(address(0)), one(address(0))))),
            "zero timelock"
        );
    }

    function grant(bytes32 role, address account) internal {
        vm.prank(address(timelock));
        timelock.grantRole(role, account);
    }

    function three(address first, address second, address third) internal pure returns (address[] memory) {
        address[] memory list = new address[](3);
        list[0] = first;
        list[1] = second;
        list[2] = third;
        return list;
    }

    function testCheckAccountWithoutCodeRaisesTimelockNotDeployed(address account, bytes32 codehash, uint256 balance)
        external
    {
        vm.assume(account != address(0));
        vm.assume(account.code.length == 0);
        vm.assume(codehash != bytes32(0));
        vm.deal(account, balance);
        vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, account));
        kind.check(abi.encode(declaration(account, codehash, DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckFundedAccountDeclaredAtEmptyCodeHashRaisesTimelockNotDeployed() external {
        address account = makeAddr("funded");
        vm.deal(account, 1);
        assertEq(account.codehash, keccak256(""));
        vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, account));
        kind.check(abi.encode(declaration(account, keccak256(""), DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckRefusesZeroCodehash() external view {
        assertEq(
            kind.check(
                abi.encode(declaration(address(timelock), bytes32(0), DELAY, one(SAFE), one(address(0)), one(SAFE)))
            ),
            "zero codehash"
        );
    }

    function testCheckRefusesZeroTimelockBeforeZeroCodehash() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(0), bytes32(0), DELAY, one(SAFE), one(address(0)), one(SAFE)))),
            "zero timelock"
        );
    }

    function testCheckRefusesZeroCodehashBeforeExecutorsAndMembers() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), bytes32(0), DELAY, one(SAFE), one(A), one(SAFE)))),
            "zero codehash"
        );
        assertEq(
            kind.check(
                abi.encode(
                    declaration(address(timelock), bytes32(0), DELAY, one(address(0)), one(address(0)), one(SAFE))
                )
            ),
            "zero codehash"
        );
        assertEq(
            kind.check(
                abi.encode(declaration(address(timelock), bytes32(0), DELAY, two(A, A), one(address(0)), one(SAFE)))
            ),
            "zero codehash"
        );
    }

    function testCheckRefusesZeroCodehashBeforeAnyLiveCheck(address account) external view {
        vm.assume(account != address(0));
        assertEq(
            kind.check(abi.encode(declaration(account, bytes32(0), DELAY, one(SAFE), one(address(0)), one(SAFE)))),
            "zero codehash"
        );
    }

    function testCheckAcceptsCodehashOfTheDeployedCode() external view {
        assertEq(
            kind.check(
                abi.encode(
                    declaration(
                        address(timelock),
                        keccak256(address(timelock).code),
                        DELAY,
                        one(SAFE),
                        one(address(0)),
                        one(SAFE)
                    )
                )
            ),
            ""
        );
    }

    function testCheckWrongCodehashRaisesTimelockCodehashMismatch(bytes32 wrong) external {
        bytes32 actual = keccak256(address(timelock).code);
        vm.assume(wrong != bytes32(0));
        vm.assume(wrong != actual);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector, address(timelock), wrong, actual
            )
        );
        kind.check(abi.encode(declaration(address(timelock), wrong, DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckTimelockWithCodeReplacedRaisesTimelockCodehashMismatch() external {
        bytes memory declared = inState();
        bytes32 original = keccak256(address(timelock).code);
        bytes memory replacement = address(kind).code;
        assertEq(kind.check(declared), "");
        vm.etch(address(timelock), replacement);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                address(timelock),
                original,
                keccak256(replacement)
            )
        );
        kind.check(declared);
    }

    function testCheckWrongCodehashOnContractWithoutRoleFunctionsRaisesTimelockCodehashMismatch() external {
        bytes32 timelockHash = keccak256(address(timelock).code);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                address(kind),
                timelockHash,
                keccak256(address(kind).code)
            )
        );
        kind.check(abi.encode(declaration(address(kind), timelockHash, DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckCodehashMismatchIsRaisedBeforeEveryRoleRefusal() external {
        bytes32 otherHash = keccak256(address(kind).code);
        grant(bytes32(0), address(0));
        grant(PROPOSER_ROLE, address(0));
        grant(CANCELLER_ROLE, address(0));
        grant(bytes32(0), SAFE);
        vm.prank(address(timelock));
        timelock.renounceRole(bytes32(0), address(timelock));

        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                address(timelock),
                otherHash,
                keccak256(address(timelock).code)
            )
        );
        kind.check(abi.encode(declaration(address(timelock), otherHash, DELAY, one(SAFE), one(address(0)), one(SAFE))));

        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector, address(timelock), bytes32(0), address(timelock)
            )
        );
        kind.check(inState());
    }

    function testCheckLiveOrderIsNotDeployedThenCodehashMismatchThenRoles() external {
        address account = makeAddr("account");
        bytes memory timelockCode = address(timelock).code;
        bytes32 timelockHash = keccak256(timelockCode);
        bytes32 otherHash = keccak256(address(kind).code);
        bytes memory wrong = abi.encode(declaration(account, otherHash, DELAY, one(SAFE), one(address(0)), one(SAFE)));

        vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, account));
        kind.check(wrong);

        vm.etch(account, timelockCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector, account, otherHash, timelockHash
            )
        );
        kind.check(wrong);

        vm.expectRevert(
            abi.encodeWithSelector(LibTimelockController.TimelockMissingRole.selector, account, bytes32(0), account)
        );
        kind.check(abi.encode(declaration(account, timelockHash, DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckOnUndeployedTimelockReturnsEveryDeclarationRefusalBeforeTimelockNotDeployed() external {
        address undeployed = makeAddr("undeployed");
        assertEq(
            kind.check(abi.encode(declaration(undeployed, DELAY, one(SAFE), two(A, B), one(SAFE)))), "executor not open"
        );
        assertEq(
            kind.check(abi.encode(declaration(undeployed, DELAY, one(address(0)), one(address(0)), one(SAFE)))),
            "zero address outside executors"
        );
        assertEq(
            kind.check(abi.encode(declaration(undeployed, DELAY, one(SAFE), one(address(0)), one(address(0))))),
            "zero address outside executors"
        );
        assertEq(
            kind.check(abi.encode(declaration(undeployed, DELAY, two(A, A), one(address(0)), one(SAFE)))),
            "duplicate member"
        );
        vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, undeployed));
        kind.check(abi.encode(declaration(undeployed, DELAY, one(SAFE), one(address(0)), one(SAFE))));
    }

    function testCheckTimelockWithoutItsOwnAdminRoleRaisesTimelockMissingRole() external {
        vm.prank(address(timelock));
        timelock.renounceRole(bytes32(0), address(timelock));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector, address(timelock), bytes32(0), address(timelock)
            )
        );
        kind.check(inState());
    }

    function testCheckZeroAddressHoldingAdminRaisesTimelockUnexpectedRole() external {
        grant(bytes32(0), address(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockUnexpectedRole.selector, address(timelock), bytes32(0), address(0)
            )
        );
        kind.check(inState());
    }

    function testCheckZeroAddressHoldingProposerRaisesTimelockUnexpectedRole() external {
        grant(PROPOSER_ROLE, address(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockUnexpectedRole.selector, address(timelock), PROPOSER_ROLE, address(0)
            )
        );
        kind.check(inState());
    }

    function testCheckZeroAddressHoldingCancellerRaisesTimelockUnexpectedRole() external {
        grant(CANCELLER_ROLE, address(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockUnexpectedRole.selector, address(timelock), CANCELLER_ROLE, address(0)
            )
        );
        kind.check(inState());
    }

    function testCheckDeclaredProposerHoldingAdminRaisesTimelockUnexpectedRole(uint256 count, uint256 index) external {
        count = bound(count, 1, 8);
        index = bound(index, 0, count - 1);
        address[] memory proposers = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            proposers[i] = address(uint160(0x9000 + i));
        }
        bytes memory declared = abi.encode(declaration(address(timelock), DELAY, proposers, one(address(0)), one(SAFE)));
        assertEq(kind.check(declared), "");
        grant(bytes32(0), proposers[index]);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockUnexpectedRole.selector, address(timelock), bytes32(0), proposers[index]
            )
        );
        kind.check(declared);
    }

    function testCheckLastOfThreeDeclaredProposersHoldingAdminRaisesTimelockUnexpectedRole() external {
        grant(bytes32(0), B);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockUnexpectedRole.selector, address(timelock), bytes32(0), B
            )
        );
        kind.check(abi.encode(declaration(address(timelock), DELAY, three(SAFE, A, B), one(address(0)), one(SAFE))));
    }

    function testCheckDeclarationRefusalsReturnBeforeLiveRoleChecks() external {
        vm.prank(address(timelock));
        timelock.renounceRole(bytes32(0), address(timelock));
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(A, B), one(SAFE)))),
            "executor not open"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(address(0)), one(address(0)), one(SAFE)))),
            "zero address outside executors"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, two(A, A), one(address(0)), one(SAFE)))),
            "duplicate member"
        );
    }

    function testCheckLiveRoleOrderIsOwnAdminThenZeroAdminProposerCancellerThenDeclaredProposers() external {
        bytes memory declared =
            abi.encode(declaration(address(timelock), DELAY, two(A, SAFE), one(address(0)), one(SAFE)));
        grant(bytes32(0), B);
        grant(bytes32(0), address(0));
        grant(PROPOSER_ROLE, address(0));
        grant(CANCELLER_ROLE, address(0));
        grant(bytes32(0), A);
        grant(bytes32(0), SAFE);
        vm.prank(address(timelock));
        timelock.renounceRole(bytes32(0), address(timelock));

        bytes4 unexpected = LibTimelockController.TimelockUnexpectedRole.selector;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector, address(timelock), bytes32(0), address(timelock)
            )
        );
        kind.check(declared);

        vm.prank(B);
        timelock.grantRole(bytes32(0), address(timelock));
        vm.expectRevert(abi.encodeWithSelector(unexpected, address(timelock), bytes32(0), address(0)));
        kind.check(declared);

        vm.prank(B);
        timelock.revokeRole(bytes32(0), address(0));
        vm.expectRevert(abi.encodeWithSelector(unexpected, address(timelock), PROPOSER_ROLE, address(0)));
        kind.check(declared);

        vm.prank(B);
        timelock.revokeRole(PROPOSER_ROLE, address(0));
        vm.expectRevert(abi.encodeWithSelector(unexpected, address(timelock), CANCELLER_ROLE, address(0)));
        kind.check(declared);

        vm.prank(B);
        timelock.revokeRole(CANCELLER_ROLE, address(0));
        vm.expectRevert(abi.encodeWithSelector(unexpected, address(timelock), bytes32(0), A));
        kind.check(declared);

        vm.prank(B);
        timelock.revokeRole(bytes32(0), A);
        vm.expectRevert(abi.encodeWithSelector(unexpected, address(timelock), bytes32(0), SAFE));
        kind.check(declared);

        vm.prank(B);
        timelock.revokeRole(bytes32(0), SAFE);
        vm.prank(B);
        timelock.renounceRole(bytes32(0), B);
        assertEq(kind.check(declared), "");
    }

    function testDescribeListsDelayAndRoleSets() external view {
        assertEq(
            kind.describe(
                "governance",
                abi.encode(declaration(address(timelock), DELAY, two(SAFE, A), one(address(0)), one(SAFE)))
            ),
            "governance minDelay 172800, proposers [0x0000000000000000000000000000000000005aFE,"
            "0x00000000000000000000000000000000000000A1], executors [0x0000000000000000000000000000000000000000], "
            "cancellers [0x0000000000000000000000000000000000005aFE]"
        );
    }

    function testEmitJsonIsTheDeclaration() external view {
        TimelockDeclaration memory declared =
            declaration(address(timelock), DELAY, two(SAFE, A), one(address(0)), one(SAFE));
        string memory json = string.concat("{", kind.emitJson(abi.encode(declared)), "}");
        assertEq(vm.parseJsonAddress(json, ".timelock"), address(timelock));
        assertEq(vm.parseJsonBytes32(json, ".codehash"), keccak256(address(timelock).code));
        assertEq(vm.parseJsonUint(json, ".minDelay"), DELAY);
        address[] memory proposers = vm.parseJsonAddressArray(json, ".proposers");
        assertEq(proposers.length, 2);
        assertEq(proposers[0], SAFE);
        assertEq(proposers[1], A);
        address[] memory executors = vm.parseJsonAddressArray(json, ".executors");
        assertEq(executors.length, 1);
        assertEq(executors[0], address(0));
        address[] memory cancellers = vm.parseJsonAddressArray(json, ".cancellers");
        assertEq(cancellers.length, 1);
        assertEq(cancellers[0], SAFE);
    }

    function testEmitJsonIsChecksummedTimelockThenPaddedCodehashThenDelayAndRoleSets() external view {
        assertEq(
            kind.emitJson(
                abi.encode(
                    declaration(TEXT_TIMELOCK, LEADING_ZERO_HASH, DELAY, two(SAFE, A), one(address(0)), one(SAFE))
                )
            ),
            "\"timelock\":\"0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\",\"codehash\":\"0x000000000000000000000000000000000000000000000000000000000000c0de\",\"minDelay\":172800,\"proposers\":[\"0x0000000000000000000000000000000000005aFE\",\"0x00000000000000000000000000000000000000A1\"],\"executors\":[\"0x0000000000000000000000000000000000000000\"],\"cancellers\":[\"0x0000000000000000000000000000000000005aFE\"]"
        );
    }

    function testEmitJsonEmptyRoleSetsAreEmptyArrays() external view {
        string memory json = string.concat(
            "{",
            kind.emitJson(
                abi.encode(declaration(address(timelock), 0, new address[](0), new address[](0), new address[](0)))
            ),
            "}"
        );
        assertEq(vm.parseJsonUint(json, ".minDelay"), 0);
        assertEq(vm.parseJsonAddressArray(json, ".proposers").length, 0);
        assertEq(vm.parseJsonAddressArray(json, ".executors").length, 0);
        assertEq(vm.parseJsonAddressArray(json, ".cancellers").length, 0);
    }
}
