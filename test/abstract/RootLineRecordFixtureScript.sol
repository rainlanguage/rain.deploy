// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "../../src/abstract/SafeBundleScript.sol";
import {IRecordScriptHooks} from "../../src/abstract/RootLineRecordScriptTest.sol";
import {IMigrationScript, ScriptDeclaration} from "../../src/interface/IMigrationScript.sol";
import {LibMigrationRegistry} from "../../src/lib/LibMigrationRegistry.sol";
import {LibRegistryAuthority} from "../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../src/lib/LibSafeTx.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";

bytes32 constant FIXTURE_ROOT_LINE_NAMESPACE = keccak256("fixture-root-line");

error LineNotAtOnto(bytes32 head);
error SafeNotApproved(address safe);
error RecordMismatch(bytes32 id, uint256 expected, uint256 actual);
error LineHeadMismatch(bytes32 head);

/// @dev A record script whose bundle is its record on the root's fixture line, nothing else.
abstract contract RootLineRecordFixtureScript is SafeBundleScript, IMigrationScript, IRecordScriptHooks {
    Safe internal immutable iSafe;

    constructor(Safe bundleSafe) {
        iSafe = bundleSafe;
    }

    function declaredId() internal pure virtual returns (bytes32);

    function declaredOnto() internal pure virtual returns (bytes32);

    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({id: declaredId(), onto: declaredOnto()});
    }

    function safe() internal view override returns (Safe) {
        return iSafe;
    }

    function preflight() internal view override {
        address root = LibRegistryAuthority.ROOT_AUTHORITY;
        if (!LibMigrationRegistry.approvedV5(root, FIXTURE_ROOT_LINE_NAMESPACE, address(iSafe))) {
            revert SafeNotApproved(address(iSafe));
        }
        bytes32 head = LibMigrationRegistry.headV5(root, FIXTURE_ROOT_LINE_NAMESPACE);
        if (head != declaredOnto()) revert LineNotAtOnto(head);
    }

    function authorBundle() internal view override returns (SafeTx[] memory) {
        address root = LibRegistryAuthority.ROOT_AUTHORITY;
        (address to, bytes memory data) = LibMigrationRegistry.applyMigrationV4Call(
            root,
            FIXTURE_ROOT_LINE_NAMESPACE,
            declaredId(),
            LibMigrationRegistry.onto(root, FIXTURE_ROOT_LINE_NAMESPACE, declaredOnto()),
            ""
        );
        SafeTx[] memory txs = new SafeTx[](1);
        txs[0] = SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
        return txs;
    }

    function assertPostState() internal view override {
        address root = LibRegistryAuthority.ROOT_AUTHORITY;
        uint256 applied = LibMigrationRegistry.appliedV5(root, FIXTURE_ROOT_LINE_NAMESPACE, declaredId());
        // forge-lint: disable-next-line(block-timestamp)
        if (applied != block.timestamp) revert RecordMismatch(declaredId(), block.timestamp, applied);
        bytes32 head = LibMigrationRegistry.headV5(root, FIXTURE_ROOT_LINE_NAMESPACE);
        if (head != declaredId()) revert LineHeadMismatch(head);
    }

    function artifactPath() internal pure override returns (string memory) {
        return "out/root-line-record-fixture.json";
    }

    function bundleName() internal pure override returns (string memory) {
        return "Fixture: root line record";
    }

    function callPreflight() external view {
        preflight();
    }

    function callAuthorBundle() external view returns (SafeTx[] memory) {
        return authorBundle();
    }

    function callAssertPostState() external view {
        assertPostState();
    }
}
