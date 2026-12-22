// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {ModuleManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/ModuleManager.sol";
import {GuardManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/GuardManager.sol";
import {FallbackManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/FallbackManager.sol";
import {StorageAccessible} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/StorageAccessible.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafe} from "../../lib/LibSafe.sol";

struct SafePolicyDeclaration {
    address payable safe;
    address[] owners;
    uint256 threshold;
    address[] modules;
    address guard;
    address fallbackHandler;
    bytes32 fallbackHandlerCodehash;
}

/// Every planned call is a Safe self-call: target is the Safe itself.
contract SafePolicyResourceKind is IResourceKind {
    /// One page larger than any declaration this kind accepts, so a full page
    /// proves undeclared modules exist beyond the declared ones.
    uint256 internal constant MODULE_PAGE_SIZE = 64;
    error TooManyModules(address safe);
    error FallbackHandlerNotDeployed(address safe, address fallbackHandler);

    function resource(string memory label, SafePolicyDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "safe-policy";
    }

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function declaredSafe(bytes memory data) external pure returns (address) {
        return decode(data).safe;
    }

    function decode(bytes memory data) internal pure returns (SafePolicyDeclaration memory) {
        return abi.decode(data, (SafePolicyDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        address safe = decode(data).safe;
        Observation[] memory observations = new Observation[](5);
        observations[0] = Observation({
            form: ObservationForm.StaticCall, target: safe, data: abi.encodeCall(OwnerManager.getOwners, ())
        });
        observations[1] = Observation({
            form: ObservationForm.StaticCall, target: safe, data: abi.encodeCall(OwnerManager.getThreshold, ())
        });
        observations[2] = Observation({
            form: ObservationForm.StaticCall,
            target: safe,
            data: abi.encodeCall(ModuleManager.getModulesPaginated, (LibSafe.SAFE_MODULES_SENTINEL, MODULE_PAGE_SIZE))
        });
        observations[3] = Observation({
            form: ObservationForm.StaticCall,
            target: safe,
            data: abi.encodeCall(StorageAccessible.getStorageAt, (uint256(LibSafe.SAFE_GUARD_STORAGE_SLOT), 1))
        });
        observations[4] = Observation({
            form: ObservationForm.StaticCall,
            target: safe,
            data: abi.encodeCall(
                StorageAccessible.getStorageAt, (uint256(LibSafe.SAFE_FALLBACK_HANDLER_STORAGE_SLOT), 1)
            )
        });
        return observations;
    }

    function check(bytes memory data) external view returns (string memory) {
        SafePolicyDeclaration memory declaration = decode(data);
        if (declaration.safe == address(0)) {
            return "zero safe";
        }
        if (declaration.threshold == 0 || declaration.threshold > declaration.owners.length) {
            return "threshold out of range";
        }
        if (declaration.modules.length >= MODULE_PAGE_SIZE) {
            return "too many modules";
        }
        string memory reason = checkList(declaration.owners, "owner", LibSafe.SAFE_OWNERS_SENTINEL);
        if (bytes(reason).length != 0) {
            return reason;
        }
        reason = checkList(declaration.modules, "module", LibSafe.SAFE_MODULES_SENTINEL);
        if (bytes(reason).length != 0) {
            return reason;
        }
        if (declaration.fallbackHandler == address(0) && declaration.fallbackHandlerCodehash != bytes32(0)) {
            return "codehash of no fallback handler";
        }
        if (declaration.fallbackHandler != address(0) && declaration.fallbackHandlerCodehash == bytes32(0)) {
            return "zero fallback handler codehash";
        }
        LibSafe.assertIdentity(Safe(declaration.safe));
        if (declaration.fallbackHandler != address(0)) {
            if (declaration.fallbackHandler.code.length == 0) {
                revert FallbackHandlerNotDeployed(declaration.safe, declaration.fallbackHandler);
            }
            LibSafe.assertCodehash(declaration.fallbackHandler, declaration.fallbackHandlerCodehash);
        }
        return "";
    }

    function checkList(address[] memory list, string memory what, address sentinel)
        internal
        pure
        returns (string memory)
    {
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i] == address(0) || list[i] == sentinel) {
                return string.concat("invalid ", what);
            }
            for (uint256 j = 0; j < i; j++) {
                if (list[i] == list[j]) {
                    return string.concat("duplicate ", what);
                }
            }
        }
        return "";
    }

    function contains(address[] memory set, uint256 length, address account) internal pure returns (bool) {
        for (uint256 i = 0; i < length; i++) {
            if (set[i] == account) return true;
        }
        return false;
    }

    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        SafePolicyDeclaration memory declaration = decode(data);
        for (uint256 i = 0; i < results.length; i++) {
            if (!results[i].success) {
                revert ObservationReverted(results[i].target, results[i].data, results[i].returnData);
            }
        }
        address[] memory owners = abi.decode(results[0].returnData, (address[]));
        uint256 threshold = abi.decode(results[1].returnData, (uint256));
        (address[] memory modules, address next) = abi.decode(results[2].returnData, (address[], address));
        if (next != LibSafe.SAFE_MODULES_SENTINEL) {
            revert TooManyModules(declaration.safe);
        }

        PlannedCall[] memory calls = new PlannedCall[](
            2 * (declaration.owners.length + owners.length + declaration.modules.length + modules.length) + 3
        );
        uint256 cursor = planOwnersAndThreshold(calls, 0, label, declaration, owners, threshold);
        cursor = planModules(calls, cursor, label, declaration, modules);
        cursor = planBinds(
            calls,
            cursor,
            label,
            declaration,
            abi.decode(abi.decode(results[3].returnData, (bytes)), (address)),
            abi.decode(abi.decode(results[4].returnData, (bytes)), (address))
        );
        assembly ("memory-safe") {
            mstore(calls, cursor)
        }
        return calls;
    }

    function planBinds(
        PlannedCall[] memory calls,
        uint256 cursor,
        string memory label,
        SafePolicyDeclaration memory declaration,
        address guard,
        address fallbackHandler
    ) internal pure returns (uint256) {
        if (guard != declaration.guard) {
            calls[cursor++] = selfCall(
                bytes32(0),
                bytes32(0),
                declaration.safe,
                abi.encodeCall(GuardManager.setGuard, (declaration.guard)),
                string.concat("set guard of ", label, " to ", Strings.toHexString(declaration.guard))
            );
        }
        if (fallbackHandler != declaration.fallbackHandler) {
            calls[cursor++] = selfCall(
                bytes32(0),
                bytes32(0),
                declaration.safe,
                abi.encodeCall(FallbackManager.setFallbackHandler, (declaration.fallbackHandler)),
                string.concat(
                    "set fallback handler of ", label, " to ", Strings.toHexString(declaration.fallbackHandler)
                )
            );
        }
        return cursor;
    }

    function planOwnersAndThreshold(
        PlannedCall[] memory calls,
        uint256 cursor,
        string memory label,
        SafePolicyDeclaration memory declaration,
        address[] memory owners,
        uint256 threshold
    ) internal pure returns (uint256) {
        uint256 finalThreshold;
        (cursor, finalThreshold) = planOwners(calls, cursor, label, declaration, owners, threshold);
        if (finalThreshold != declaration.threshold) {
            calls[cursor++] = selfCall(
                bytes32(0),
                bytes32(0),
                declaration.safe,
                abi.encodeCall(OwnerManager.changeThreshold, (declaration.threshold)),
                string.concat("set threshold of ", label, " to ", Strings.toString(declaration.threshold))
            );
        }
        return cursor;
    }

    /// Simulates Safe's owner linked list: adds insert at the head, removes
    /// name their predecessor. The threshold stays valid after every call.
    function planOwners(
        PlannedCall[] memory calls,
        uint256 cursor,
        string memory label,
        SafePolicyDeclaration memory declaration,
        address[] memory observed,
        uint256 threshold
    ) internal pure returns (uint256, uint256) {
        address[] memory list = new address[](observed.length + declaration.owners.length);
        uint256 length = 0;
        for (uint256 i = declaration.owners.length; i > 0; i--) {
            address owner = declaration.owners[i - 1];
            if (contains(observed, observed.length, owner)) continue;
            list[length++] = owner;
            calls[cursor++] = selfCall(
                LibEdge.controls(owner, declaration.safe, LibEdge.SAFE_OWNER),
                bytes32(0),
                declaration.safe,
                abi.encodeCall(OwnerManager.addOwnerWithThreshold, (owner, threshold)),
                string.concat("add owner ", Strings.toHexString(owner), " to ", label)
            );
        }
        for (uint256 i = 0; i < length / 2; i++) {
            (list[i], list[length - 1 - i]) = (list[length - 1 - i], list[i]);
        }
        for (uint256 i = 0; i < observed.length; i++) {
            list[length++] = observed[i];
        }
        uint256 index = 0;
        while (index < length) {
            address owner = list[index];
            if (contains(declaration.owners, declaration.owners.length, owner)) {
                index++;
                continue;
            }
            if (threshold > length - 1) {
                threshold = length - 1;
            }
            calls[cursor++] = selfCall(
                bytes32(0),
                LibEdge.controls(owner, declaration.safe, LibEdge.SAFE_OWNER),
                declaration.safe,
                abi.encodeCall(
                    OwnerManager.removeOwner,
                    (index == 0 ? LibSafe.SAFE_OWNERS_SENTINEL : list[index - 1], owner, threshold)
                ),
                string.concat("remove owner ", Strings.toHexString(owner), " from ", label)
            );
            for (uint256 j = index; j + 1 < length; j++) {
                list[j] = list[j + 1];
            }
            length--;
        }
        return (cursor, threshold);
    }

    /// Same linked-list simulation as owners.
    function planModules(
        PlannedCall[] memory calls,
        uint256 cursor,
        string memory label,
        SafePolicyDeclaration memory declaration,
        address[] memory observed
    ) internal pure returns (uint256) {
        address[] memory list = new address[](observed.length + declaration.modules.length);
        uint256 length = 0;
        for (uint256 i = declaration.modules.length; i > 0; i--) {
            address module = declaration.modules[i - 1];
            if (contains(observed, observed.length, module)) continue;
            list[length++] = module;
            calls[cursor++] = selfCall(
                LibEdge.controls(module, declaration.safe, LibEdge.SAFE_MODULE),
                bytes32(0),
                declaration.safe,
                abi.encodeCall(ModuleManager.enableModule, (module)),
                string.concat("enable module ", Strings.toHexString(module), " on ", label)
            );
        }
        for (uint256 i = 0; i < length / 2; i++) {
            (list[i], list[length - 1 - i]) = (list[length - 1 - i], list[i]);
        }
        for (uint256 i = 0; i < observed.length; i++) {
            list[length++] = observed[i];
        }
        uint256 index = 0;
        while (index < length) {
            address module = list[index];
            if (contains(declaration.modules, declaration.modules.length, module)) {
                index++;
                continue;
            }
            calls[cursor++] = selfCall(
                bytes32(0),
                LibEdge.controls(module, declaration.safe, LibEdge.SAFE_MODULE),
                declaration.safe,
                abi.encodeCall(
                    ModuleManager.disableModule, (index == 0 ? LibSafe.SAFE_MODULES_SENTINEL : list[index - 1], module)
                ),
                string.concat("disable module ", Strings.toHexString(module), " on ", label)
            );
            for (uint256 j = index; j + 1 < length; j++) {
                list[j] = list[j + 1];
            }
            length--;
        }
        return cursor;
    }

    /// A zero `created` or `destroyed` edge is none.
    function selfCall(bytes32 created, bytes32 destroyed, address safe, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: address(0),
            target: safe,
            data: data,
            description: description,
            uses: new bytes32[](0),
            creates: edges(created),
            destroys: edges(destroyed)
        });
    }

    function edges(bytes32 edge) internal pure returns (bytes32[] memory) {
        return edge == bytes32(0) ? new bytes32[](0) : LibEdge.one(edge);
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        SafePolicyDeclaration memory declaration = decode(data);
        return string.concat(
            label,
            " owned by ",
            Strings.toString(declaration.threshold),
            " of [",
            joinAddresses(declaration.owners, false),
            "], modules [",
            joinAddresses(declaration.modules, false),
            "], guard ",
            Strings.toHexString(declaration.guard),
            ", fallback handler ",
            Strings.toHexString(declaration.fallbackHandler)
        );
    }

    function joinAddresses(address[] memory list, bool quoted) internal pure returns (string memory) {
        string memory joined = "";
        for (uint256 i = 0; i < list.length; i++) {
            string memory item =
                quoted ? string.concat("\"", Strings.toChecksumHexString(list[i]), "\"") : Strings.toHexString(list[i]);
            joined = string.concat(joined, i == 0 ? "" : quoted ? "," : ", ", item);
        }
        return joined;
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        SafePolicyDeclaration memory declaration = decode(data);
        return string.concat(
            "\"safe\":\"",
            Strings.toChecksumHexString(declaration.safe),
            "\",\"owners\":[",
            joinAddresses(declaration.owners, true),
            "],\"threshold\":",
            Strings.toString(declaration.threshold),
            ",\"modules\":[",
            joinAddresses(declaration.modules, true),
            "],\"guard\":\"",
            Strings.toChecksumHexString(declaration.guard),
            "\",\"fallbackHandler\":\"",
            Strings.toChecksumHexString(declaration.fallbackHandler),
            "\",\"fallbackHandlerCodehash\":\"",
            Strings.toHexString(uint256(declaration.fallbackHandlerCodehash), 32),
            "\""
        );
    }
}
