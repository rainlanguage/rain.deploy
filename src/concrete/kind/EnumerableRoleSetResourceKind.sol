// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";

struct EnumerableRoleSetDeclaration {
    address target;
    string roleName;
    bytes32 role;
    address[] members;
}

/// The declared members are the WHOLE role: holders not declared are revoked.
contract EnumerableRoleSetResourceKind is IResourceKind {
    function resource(string memory label, EnumerableRoleSetDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "enumerable-role-set";
    }

    function decode(bytes memory data) internal pure returns (EnumerableRoleSetDeclaration memory) {
        return abi.decode(data, (EnumerableRoleSetDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        EnumerableRoleSetDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            target: declaration.target, data: abi.encodeCall(AccessControlEnumerable.getRoleMembers, (declaration.role))
        });
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        EnumerableRoleSetDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        for (uint256 i = 0; i < declaration.members.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                if (declaration.members[i] == declaration.members[j]) {
                    return "duplicate member";
                }
            }
        }
        return "";
    }

    function contains(address[] memory set, address account) internal pure returns (bool) {
        for (uint256 i = 0; i < set.length; i++) {
            if (set[i] == account) return true;
        }
        return false;
    }

    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        EnumerableRoleSetDeclaration memory declaration = decode(data);
        if (!results[0].success) {
            revert ObservationReverted(results[0].target, results[0].data, results[0].returnData);
        }
        address[] memory held = abi.decode(results[0].returnData, (address[]));
        PlannedCall[] memory calls = new PlannedCall[](declaration.members.length + held.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.members.length; i++) {
            address member = declaration.members[i];
            if (contains(held, member)) continue;
            calls[cursor++] = PlannedCall({
                ordering: CallOrdering.Grant,
                timelock: address(0),
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.grantRole, (declaration.role, member)),
                description: string.concat(
                    "grant ", declaration.roleName, " on ", label, " to ", Strings.toHexString(member)
                )
            });
        }
        for (uint256 i = 0; i < held.length; i++) {
            address holder = held[i];
            if (contains(declaration.members, holder)) continue;
            calls[cursor++] = PlannedCall({
                ordering: CallOrdering.Revoke,
                timelock: address(0),
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.revokeRole, (declaration.role, holder)),
                description: string.concat(
                    "revoke ", declaration.roleName, " on ", label, " from ", Strings.toHexString(holder)
                )
            });
        }
        assembly ("memory-safe") {
            mstore(calls, cursor)
        }
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        EnumerableRoleSetDeclaration memory declaration = decode(data);
        string memory members = "";
        for (uint256 i = 0; i < declaration.members.length; i++) {
            members = string.concat(members, i == 0 ? "" : ", ", Strings.toHexString(declaration.members[i]));
        }
        return string.concat(declaration.roleName, " on ", label, " held by exactly [", members, "]");
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        EnumerableRoleSetDeclaration memory declaration = decode(data);
        string memory members = "";
        for (uint256 i = 0; i < declaration.members.length; i++) {
            members = string.concat(
                members, i == 0 ? "\"" : ",\"", Strings.toChecksumHexString(declaration.members[i]), "\""
            );
        }
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"role\":\"",
            Strings.escapeJSON(declaration.roleName),
            "\",\"roleHash\":\"",
            Strings.toHexString(uint256(declaration.role), 32),
            "\",\"members\":[",
            members,
            "]"
        );
    }
}
