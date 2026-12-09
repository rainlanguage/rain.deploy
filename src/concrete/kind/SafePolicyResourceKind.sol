// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";

struct SafePolicyDeclaration {
    address payable safe;
    address[] owners;
    uint256 threshold;
    address[] modules;
    address guard;
}

/// Safe 1.4.1 functions this kind calls; `abi.encodeCall` cannot take them via the `Safe` contract type (solc 9582).
interface ISafePolicy {
    function getOwners() external view returns (address[] memory);
    function getThreshold() external view returns (uint256);
    function getStorageAt(uint256 offset, uint256 length) external view returns (bytes memory);
    function addOwnerWithThreshold(address owner, uint256 threshold) external;
    function removeOwner(address prevOwner, address owner, uint256 threshold) external;
    function changeThreshold(uint256 threshold) external;
    function enableModule(address module) external;
    function disableModule(address prevModule, address module) external;
    function getModulesPaginated(address start, uint256 pageSize) external view returns (address[] memory, address);
    function setGuard(address guard) external;
}

/// Every planned call is a Safe self-call: target is the Safe itself.
contract SafePolicyResourceKind is IResourceKind {
    /// Mirrors Safe 1.4.1 `OwnerManager.SENTINEL_OWNERS` and `ModuleManager.SENTINEL_MODULES`.
    address internal constant SENTINEL = address(0x1);
    /// One page larger than any declaration this kind accepts, so a full page
    /// proves undeclared modules exist beyond the declared ones.
    uint256 internal constant MODULE_PAGE_SIZE = 64;
    /// Mirrors Safe 1.4.1 `GuardManager.GUARD_STORAGE_SLOT`.
    bytes32 internal constant GUARD_STORAGE_SLOT = keccak256("guard_manager.guard.address");

    error TooManyModules(address safe);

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

    function decode(bytes memory data) internal pure returns (SafePolicyDeclaration memory) {
        return abi.decode(data, (SafePolicyDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        address safe = decode(data).safe;
        Observation[] memory observations = new Observation[](4);
        observations[0] = Observation({target: safe, data: abi.encodeCall(ISafePolicy.getOwners, ())});
        observations[1] = Observation({target: safe, data: abi.encodeCall(ISafePolicy.getThreshold, ())});
        observations[2] = Observation({
            target: safe, data: abi.encodeCall(ISafePolicy.getModulesPaginated, (SENTINEL, MODULE_PAGE_SIZE))
        });
        observations[3] = Observation({
            target: safe, data: abi.encodeCall(ISafePolicy.getStorageAt, (uint256(GUARD_STORAGE_SLOT), 1))
        });
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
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
        string memory reason = checkList(declaration.owners, "owner");
        if (bytes(reason).length != 0) {
            return reason;
        }
        return checkList(declaration.modules, "module");
    }

    function checkList(address[] memory list, string memory what) internal pure returns (string memory) {
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i] == address(0) || list[i] == SENTINEL) {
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
        if (next != SENTINEL) {
            revert TooManyModules(declaration.safe);
        }
        address guard = abi.decode(abi.decode(results[3].returnData, (bytes)), (address));

        PlannedCall[] memory calls = new PlannedCall[](
            2 * (declaration.owners.length + owners.length + declaration.modules.length + modules.length) + 2
        );
        uint256 cursor = planOwnersAndThreshold(calls, 0, label, declaration, owners, threshold);
        cursor = planModules(calls, cursor, label, declaration, modules);
        if (guard != declaration.guard) {
            calls[cursor++] = selfCall(
                CallOrdering.Bind,
                declaration.safe,
                abi.encodeCall(ISafePolicy.setGuard, (declaration.guard)),
                string.concat("set guard of ", label, " to ", Strings.toHexString(declaration.guard))
            );
        }
        assembly ("memory-safe") {
            mstore(calls, cursor)
        }
        return calls;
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
                CallOrdering.Revoke,
                declaration.safe,
                abi.encodeCall(ISafePolicy.changeThreshold, (declaration.threshold)),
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
                CallOrdering.Grant,
                declaration.safe,
                abi.encodeCall(ISafePolicy.addOwnerWithThreshold, (owner, threshold)),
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
                CallOrdering.Revoke,
                declaration.safe,
                abi.encodeCall(ISafePolicy.removeOwner, (index == 0 ? SENTINEL : list[index - 1], owner, threshold)),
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
                CallOrdering.Grant,
                declaration.safe,
                abi.encodeCall(ISafePolicy.enableModule, (module)),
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
                CallOrdering.Revoke,
                declaration.safe,
                abi.encodeCall(ISafePolicy.disableModule, (index == 0 ? SENTINEL : list[index - 1], module)),
                string.concat("disable module ", Strings.toHexString(module), " on ", label)
            );
            for (uint256 j = index; j + 1 < length; j++) {
                list[j] = list[j + 1];
            }
            length--;
        }
        return cursor;
    }

    function selfCall(CallOrdering ordering, address safe, bytes memory data, string memory description)
        internal
        pure
        returns (PlannedCall memory)
    {
        return
            PlannedCall({ordering: ordering, timelock: address(0), target: safe, data: data, description: description});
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
            Strings.toHexString(declaration.guard)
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
            "\""
        );
    }
}
