// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {ITimelockResourceKind} from "../../../../src/interface/ITimelockResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../../src/concrete/kind/TimelockResourceKind.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract TimelockResourceKindTest is Test {
    address internal constant SAFE = address(0x5AFE);
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB2);
    uint256 internal constant DELAY = 2 days;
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
        uint256 minDelay,
        address[] memory proposers,
        address[] memory executors,
        address[] memory cancellers
    ) internal pure returns (TimelockDeclaration memory) {
        return TimelockDeclaration({
            timelock: timelockAddress,
            minDelay: minDelay,
            proposers: proposers,
            executors: executors,
            cancellers: cancellers
        });
    }

    /// The deployed state: the Safe proposes and, through the constructor, cancels.
    function inState() internal view returns (bytes memory) {
        return abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(address(0)), one(SAFE)));
    }

    function planObserved(bytes memory declared) internal view returns (PlannedCall[] memory) {
        return kind.plan(SAFE, "governance", declared, LibDeclaredState.observe(kind.observe(declared)));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        TimelockDeclaration memory declared =
            declaration(address(timelock), DELAY, one(SAFE), one(address(0)), one(SAFE));
        Resource memory resource = kind.resource("governance", declared);
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "governance");
        assertEq(resource.data, abi.encode(declared));
    }

    function testSupportsTimelockKindAndErc165Interfaces() external view {
        assertTrue(kind.supportsInterface(type(ITimelockResourceKind).interfaceId));
        assertTrue(kind.supportsInterface(type(IERC165).interfaceId));
        assertFalse(kind.supportsInterface(type(IResourceKind).interfaceId));
        assertFalse(kind.supportsInterface(0xffffffff));
    }

    function testDeclaredExecutorsForTheDeclaredTimelockAreTheDeclarationsInOrder() external view {
        (bool declared, address[] memory executors) = kind.declaredExecutors(
            abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(B, A), one(SAFE))), address(timelock)
        );
        assertTrue(declared);
        assertEq(executors.length, 2);
        assertEq(executors[0], B);
        assertEq(executors[1], A);
    }

    function testDeclaredExecutorsEmptyRoleSetIsDeclaredAndEmpty() external view {
        (bool declared, address[] memory executors) = kind.declaredExecutors(
            abi.encode(declaration(address(timelock), DELAY, one(SAFE), new address[](0), one(SAFE))), address(timelock)
        );
        assertTrue(declared);
        assertEq(executors.length, 0);
    }

    function testDeclaredExecutorsForAnotherTimelockIsUndeclaredAndEmpty() external view {
        (bool declared, address[] memory executors) = kind.declaredExecutors(
            abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(B, A), one(SAFE))), address(0x7117)
        );
        assertFalse(declared);
        assertEq(executors.length, 0);
    }

    function testNameIsTimelock() external view {
        assertEq(kind.name(), "timelock");
    }

    function testObserveIsMinDelayThenHasRolePerMemberProposersExecutorsCancellers() external view {
        Observation[] memory observations =
            kind.observe(abi.encode(declaration(address(timelock), DELAY, two(A, B), one(address(0)), one(SAFE))));
        assertEq(observations.length, 5);
        for (uint256 i = 0; i < observations.length; i++) {
            assertEq(observations[i].target, address(timelock));
        }
        assertEq(observations[0].data, abi.encodeCall(TimelockController.getMinDelay, ()));
        assertEq(observations[1].data, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, A)));
        assertEq(observations[2].data, abi.encodeCall(IAccessControl.hasRole, (PROPOSER_ROLE, B)));
        assertEq(observations[3].data, abi.encodeCall(IAccessControl.hasRole, (EXECUTOR_ROLE, address(0))));
        assertEq(observations[4].data, abi.encodeCall(IAccessControl.hasRole, (CANCELLER_ROLE, SAFE)));
    }

    function testObserveNoMembersIsMinDelayOnly() external view {
        Observation[] memory observations = kind.observe(
            abi.encode(declaration(address(timelock), DELAY, new address[](0), new address[](0), new address[](0)))
        );
        assertEq(observations.length, 1);
        assertEq(observations[0].data, abi.encodeCall(TimelockController.getMinDelay, ()));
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
        for (uint256 i = 0; i < 3; i++) {
            assertEq(uint256(calls[i].ordering), uint256(CallOrdering.Grant));
            assertEq(calls[i].timelock, address(timelock));
            assertEq(calls[i].target, address(timelock));
            assertEq(calls[i].data, data[i]);
            assertEq(calls[i].description, descriptions[i]);
        }
    }

    function testPlanDelayChangePlansTimelockedUpdateDelayLast() external view {
        bytes memory declared =
            abi.encode(declaration(address(timelock), 3 days, two(SAFE, A), one(address(0)), one(SAFE)));
        PlannedCall[] memory calls = planObserved(declared);
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(IAccessControl.grantRole, (PROPOSER_ROLE, A)));
        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Transfer));
        assertEq(calls[1].timelock, address(timelock));
        assertEq(calls[1].target, address(timelock));
        assertEq(calls[1].data, abi.encodeCall(TimelockController.updateDelay, (3 days)));
        assertEq(calls[1].description, "set minDelay on governance to 259200");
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
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declared));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(TimelockController.getMinDelay, ()),
                hex"c0ffee"
            )
        );
        kind.plan(SAFE, "governance", declared, results);
    }

    function testPlanObservationRevertedCarriesTheRevertingRoleResult() external {
        bytes memory declared = inState();
        ObservationResult[] memory results = LibDeclaredState.observe(kind.observe(declared));
        results[2] = ObservationResult({target: address(0xBAD), data: hex"0102", success: false, returnData: hex"0304"});
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, address(0xBAD), hex"0102", hex"0304")
        );
        kind.plan(SAFE, "governance", declared, results);
    }

    function testCheckRefusesZeroTimelock() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(0), DELAY, one(SAFE), one(address(0)), one(SAFE)))),
            "zero timelock"
        );
    }

    function testCheckRefusesZeroProposer() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(address(0)), one(A), one(SAFE)))),
            "zero address outside executors"
        );
    }

    function testCheckRefusesZeroCanceller() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(A), one(address(0))))),
            "zero address outside executors"
        );
    }

    function testCheckAcceptsZeroExecutor() external view {
        assertEq(kind.check(inState()), "");
    }

    function testCheckRefusesDuplicateWithinRole() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, two(A, A), one(address(0)), one(SAFE)))),
            "duplicate member"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), two(B, B), one(SAFE)))),
            "duplicate member"
        );
        assertEq(
            kind.check(abi.encode(declaration(address(timelock), DELAY, one(SAFE), one(A), two(SAFE, SAFE)))),
            "duplicate member"
        );
    }

    function testCheckAcceptsSameAccountAcrossRoles() external view {
        assertEq(kind.check(abi.encode(declaration(address(timelock), DELAY, one(A), one(A), one(A)))), "");
    }

    function testCheckRefusesZeroTimelockBeforeMembers() external view {
        assertEq(
            kind.check(abi.encode(declaration(address(0), DELAY, two(A, A), one(address(0)), one(address(0))))),
            "zero timelock"
        );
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
