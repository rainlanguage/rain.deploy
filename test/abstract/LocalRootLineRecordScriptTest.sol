// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeProxyFactory} from "safe-global-safe-smart-account-1.4.1-3/contracts/proxies/SafeProxyFactory.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {MigrationRegistry} from "../../src/concrete/MigrationRegistry.sol";
import {RootLineRecordScriptTest} from "../../src/abstract/RootLineRecordScriptTest.sol";
import {IMigrationRegistryV5} from "../../src/interface/IMigrationRegistryV5.sol";
import {ScriptDeclaration} from "../../src/interface/IMigrationScript.sol";
import {LibMigrationRegistry} from "../../src/lib/LibMigrationRegistry.sol";
import {LibMigrationRegistryDeploy} from "../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../src/lib/LibSafeTx.sol";
import {
    FIXTURE_ROOT_LINE_NAMESPACE,
    LineHeadMismatch,
    LineNotAtOnto,
    RecordMismatch,
    SafeNotApproved
} from "./RootLineRecordFixtureScript.sol";

/// @dev The fixture root line on a local chain: the real registry at its
/// pinned address and a real Safe v1.4.1 the root approves in the namespace.
abstract contract LocalRootLineRecordScriptTest is RootLineRecordScriptTest {
    Safe internal sSafe;

    function landBeforeOnto() internal virtual override {
        LibRainDeploy.etchAndDeployZoltu(vm, type(MigrationRegistry).creationCode);
        address[] memory owners = new address[](3);
        for (uint256 i = 0; i < owners.length; i++) {
            owners[i] = makeAddr(string.concat("owner", vm.toString(i)));
        }
        bytes memory setup =
            abi.encodeCall(Safe.setup, (owners, 2, address(0), "", address(0), address(0), 0, payable(address(0))));
        sSafe = Safe(payable(address(new SafeProxyFactory().createProxyWithNonce(address(new Safe()), setup, 0))));
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        LibMigrationRegistry.approveV5(FIXTURE_ROOT_LINE_NAMESPACE, address(sSafe));
    }

    function head() internal view override returns (bytes32) {
        return LibMigrationRegistry.headV5(LibRegistryAuthority.ROOT_AUTHORITY, FIXTURE_ROOT_LINE_NAMESPACE);
    }

    function applied(bytes32 migration) internal view override returns (uint256) {
        return
            LibMigrationRegistry.appliedV5(LibRegistryAuthority.ROOT_AUTHORITY, FIXTURE_ROOT_LINE_NAMESPACE, migration);
    }

    function recordTx(ScriptDeclaration memory declaration) internal pure override returns (SafeTx memory) {
        return SafeTx({
            to: LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS,
            value: 0,
            data: abi.encodeCall(
                IMigrationRegistryV5.applyMigrationV5,
                (
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    FIXTURE_ROOT_LINE_NAMESPACE,
                    declaration.id,
                    LibMigrationRegistry.onto(
                        LibRegistryAuthority.ROOT_AUTHORITY, FIXTURE_ROOT_LINE_NAMESPACE, declaration.onto
                    ),
                    ""
                )
            ),
            operation: Enum.Operation.Call
        });
    }

    function record(address writer, bytes32 id, bytes32 onto) internal override {
        vm.prank(writer);
        LibMigrationRegistry.applyMigrationV5(
            LibRegistryAuthority.ROOT_AUTHORITY,
            FIXTURE_ROOT_LINE_NAMESPACE,
            id,
            LibMigrationRegistry.onto(LibRegistryAuthority.ROOT_AUTHORITY, FIXTURE_ROOT_LINE_NAMESPACE, onto),
            ""
        );
    }

    function revokeLine(address delegate) internal override {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        LibMigrationRegistry.revokeV5(FIXTURE_ROOT_LINE_NAMESPACE, delegate);
    }

    function safeAddress() internal view override returns (address) {
        return address(sSafe);
    }

    function unexpectedLineRefusal(bytes32 lineHead) internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(LineNotAtOnto.selector, lineHead);
    }

    function writerNotApprovedRefusal(address safe) internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(SafeNotApproved.selector, safe);
    }

    function recordMismatchRefusal(bytes32 id, uint256 expected, uint256 actual)
        internal
        pure
        override
        returns (bytes memory)
    {
        return abi.encodeWithSelector(RecordMismatch.selector, id, expected, actual);
    }

    function lineHeadMismatchRefusal(bytes32 lineHead) internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(LineHeadMismatch.selector, lineHead);
    }
}
