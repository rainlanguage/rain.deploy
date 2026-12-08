// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {CallOrdering, IResourceKind, Observation, ObservationResult, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct RoleSetDeclaration {
    address target;
    string roleName;
    bytes32 role;
    address[] members;
}

contract RoleSetResourceKind is IResourceKind {
    function resource(string memory label, RoleSetDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "role-set";
    }

    function decode(bytes memory data) internal pure returns (RoleSetDeclaration memory) {
        return abi.decode(data, (RoleSetDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        RoleSetDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](declaration.members.length);
        for (uint256 i = 0; i < declaration.members.length; i++) {
            observations[i] = Observation({
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.hasRole, (declaration.role, declaration.members[i]))
            });
        }
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        RoleSetDeclaration memory declaration = decode(data);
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

    function plan(string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        RoleSetDeclaration memory declaration = decode(data);
        bool[] memory held = new bool[](results.length);
        uint256 missing = 0;
        for (uint256 i = 0; i < results.length; i++) {
            if (!results[i].success) {
                revert ObservationReverted(
                    declaration.target,
                    abi.encodeCall(IAccessControl.hasRole, (declaration.role, declaration.members[i])),
                    results[i].returnData
                );
            }
            held[i] = abi.decode(results[i].returnData, (bool));
        }
        for (uint256 i = 0; i < held.length; i++) {
            if (!held[i]) missing++;
        }
        PlannedCall[] memory calls = new PlannedCall[](missing);
        uint256 cursor = 0;
        for (uint256 i = 0; i < held.length; i++) {
            if (held[i]) continue;
            calls[cursor++] = PlannedCall({
                ordering: CallOrdering.Grant,
                timelocked: false,
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.grantRole, (declaration.role, declaration.members[i])),
                description: describeGrant(label, declaration, declaration.members[i])
            });
        }
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        RoleSetDeclaration memory declaration = decode(data);
        string memory members = "";
        for (uint256 i = 0; i < declaration.members.length; i++) {
            members = string.concat(members, i == 0 ? "" : ", ", Strings.toHexString(declaration.members[i]));
        }
        return string.concat(declaration.roleName, " on ", label, " held by [", members, "]");
    }

    function describeGrant(string memory label, RoleSetDeclaration memory declaration, address member)
        internal
        pure
        returns (string memory)
    {
        return string.concat("grant ", declaration.roleName, " on ", label, " to ", Strings.toHexString(member));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        RoleSetDeclaration memory declaration = decode(data);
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
