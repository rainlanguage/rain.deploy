// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {IMigrationRegistryV5, MIGRATION_HEAD_GENESIS} from "../interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../interface/IMigrationScript.sol";
import {SafeTx} from "../lib/LibSafeTx.sol";
import {LibSafeFork} from "../lib/LibSafeFork.sol";

/// @dev The hooks a record script's harness exposes.
interface IRecordScriptHooks {
    function callPreflight() external view;

    function callAuthorBundle() external view returns (SafeTx[] memory);

    function callAssertPostState() external view;
}

/// @title RootLineRecordScriptTest
/// @notice The line contract every record script keeps: it declares `id` onto
/// `onto`, its pre-flight refuses any line not at `onto` and a Safe the root
/// does not approve, its bundle ends with its record, and its post-state
/// refuses the record missing, stamped at another moment or buried. `setUp`
/// brings the chain to just before `onto` lands, snapshots, then lands it.
abstract contract RootLineRecordScriptTest is Test {
    IRecordScriptHooks internal sScript;
    uint256 internal sBeforeOnto;

    function newScript() internal virtual returns (IRecordScriptHooks);

    function declaredId() internal pure virtual returns (bytes32);

    function declaredOnto() internal pure virtual returns (bytes32);

    /// @dev Everything the pre-flight needs except the `onto` record.
    function landBeforeOnto() internal virtual;

    function landOnto() internal virtual;

    /// @dev Re-stamps now any state besides the record that the post-state
    /// pins to the landing block.
    function restampAtThisMoment() internal virtual {}

    function latestRecordAge() internal pure virtual returns (uint256) {
        return type(uint32).max;
    }

    /// @dev The line's head.
    function head() internal view virtual returns (bytes32);

    /// @dev When `record` landed on the line, 0 if never.
    function applied(bytes32 record) internal view virtual returns (uint256);

    /// @dev The Safe tx that records `declaration` on the line.
    function recordTx(ScriptDeclaration memory declaration) internal view virtual returns (SafeTx memory);

    /// @dev Records `id` onto `onto` on the line as `safe`.
    function record(address safe, bytes32 id, bytes32 onto) internal virtual;

    /// @dev Revokes `safe` as a writer of the line.
    function revokeLine(address safe) internal virtual;

    function safeAddress() internal view virtual returns (address);

    function unexpectedLineRefusal(bytes32 lineHead) internal view virtual returns (bytes memory);

    function writerNotApprovedRefusal(address safe) internal view virtual returns (bytes memory);

    function recordMismatchRefusal(bytes32 id, uint256 expected, uint256 actual)
        internal
        view
        virtual
        returns (bytes memory);

    function lineHeadMismatchRefusal(bytes32 lineHead) internal view virtual returns (bytes memory);

    function setUp() public virtual {
        landBeforeOnto();
        sScript = newScript();
        sBeforeOnto = vm.snapshotState();
        landOnto();
        assertEq(head(), declaredOnto(), "line at the onto");
    }

    function declared() internal pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({id: declaredId(), onto: declaredOnto()});
    }

    function executeBundlePrefix(uint256 count) internal {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        SafeTx[] memory prefix = new SafeTx[](count);
        for (uint256 txIndex = 0; txIndex < count; txIndex++) {
            prefix[txIndex] = txs[txIndex];
        }
        if (count > 0) LibSafeFork.executeBundle(vm, Safe(payable(safeAddress())), prefix);
    }

    function executeBundle() internal {
        executeBundlePrefix(sScript.callAuthorBundle().length);
    }

    function ownRecordPreflightRefusal() internal view virtual returns (bytes memory) {
        return unexpectedLineRefusal(declaredId());
    }

    function assumeUnrecorded(bytes32 candidate) internal view {
        vm.assume(candidate != bytes32(0) && candidate != MIGRATION_HEAD_GENESIS && applied(candidate) == 0);
    }

    function assumeForeign(bytes32 candidate) internal view {
        assumeUnrecorded(candidate);
        vm.assume(candidate != declaredId());
    }

    function testDeclarationIsItsRootLineRecord(uint256 chainId) external view {
        ScriptDeclaration memory declaration = IMigrationScript(address(sScript)).declaration(chainId);
        assertEq(declaration.id, declaredId(), "id");
        assertEq(declaration.onto, declaredOnto(), "onto");
    }

    function assertPreflightRefusesTheLineMovedTo(bytes32 next, bytes memory refusal) internal {
        sScript.callPreflight();
        record(safeAddress(), next, declaredOnto());
        vm.expectRevert(refusal);
        sScript.callPreflight();
    }

    function testPreflightRefusesALineMovedPastItsOnto(bytes32 next) external {
        assumeUnrecorded(next);
        assertPreflightRefusesTheLineMovedTo(
            next, next == declaredId() ? ownRecordPreflightRefusal() : unexpectedLineRefusal(next)
        );
    }

    function testPreflightRefusesTheLineAtItsOwnRecord() external {
        assertPreflightRefusesTheLineMovedTo(declaredId(), ownRecordPreflightRefusal());
    }

    function testPreflightRefusesASafeTheRootDoesNotApprove() external {
        sScript.callPreflight();
        revokeLine(safeAddress());
        vm.expectRevert(writerNotApprovedRefusal(safeAddress()));
        sScript.callPreflight();
    }

    function testBundleEndsWithItsRootLineRecord() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        SafeTx memory expected = recordTx(declared());
        SafeTx memory last = txs[txs.length - 1];
        assertEq(last.to, expected.to, "record target");
        assertEq(last.value, 0, "record value");
        assertEq(last.data, expected.data, "record calldata");
        assertEq(uint8(last.operation), uint8(Enum.Operation.Call), "record operation");
    }

    function testLandedBundleHeadsTheLineWithItsRecord() external {
        executeBundle();
        assertEq(applied(declaredId()), block.timestamp, "record stamped at the block");
        assertEq(head(), declaredId(), "record heads the line");
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheBundleWithoutItsRecord() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        vm.expectRevert(recordMismatchRefusal(declaredId(), block.timestamp, 0));
        sScript.callAssertPostState();
    }

    function testPostStateRefusesARecordFromAnotherMoment(uint256 later) external {
        later = bound(later, 1, latestRecordAge());
        executeBundle();
        uint256 recorded = block.timestamp;
        vm.warp(recorded + later);
        restampAtThisMoment();
        vm.expectRevert(recordMismatchRefusal(declaredId(), recorded + later, recorded));
        sScript.callAssertPostState();
    }

    function testPostStateRefusesALineMovedPastItsRecord(bytes32 next) external {
        assumeForeign(next);
        executeBundle();
        record(safeAddress(), next, declaredId());
        vm.expectRevert(lineHeadMismatchRefusal(next));
        sScript.callAssertPostState();
    }

    function testNoZeroOrGenesisRecordLandsOnItsOntoOrItsRecord() external {
        assertZeroAndGenesisRefusedOnto(declaredOnto());
        executeBundle();
        assertZeroAndGenesisRefusedOnto(declaredId());
        assertEq(head(), declaredId(), "line unmoved");
    }

    function assertZeroAndGenesisRefusedOnto(bytes32 onto) internal {
        vm.expectRevert(IMigrationRegistryV5.ZeroMigration.selector);
        record(safeAddress(), bytes32(0), onto);
        vm.expectRevert(IMigrationRegistryV5.GenesisMigration.selector);
        record(safeAddress(), MIGRATION_HEAD_GENESIS, onto);
    }
}
