// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SubgraphSetQuery
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";

struct RoleSetDeclaration {
    address target;
    string roleName;
    bytes32 role;
    address[] members;
}

/// Enumerable targets are read whole; other targets' holders come from the subgraph, confirmed by `hasRole`.
/// Undeclared holders are revoked either way.
contract RoleSetResourceKind is IResourceKind {
    string internal constant COLLECTION = "roleGrants";
    string internal constant FIELD_ACCOUNT = "account";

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

    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }

    function decode(bytes memory data) internal pure returns (RoleSetDeclaration memory) {
        return abi.decode(data, (RoleSetDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        RoleSetDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](declaration.members.length + 4);
        observations[0] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        });
        observations[1] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(AccessControlEnumerable.getRoleMembers, (declaration.role))
        });
        for (uint256 i = 0; i < declaration.members.length; i++) {
            observations[i + 2] = Observation({
                form: ObservationForm.StaticCall,
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.hasRole, (declaration.role, declaration.members[i]))
            });
        }
        string[] memory fields = new string[](1);
        fields[0] = FIELD_ACCOUNT;
        observations[declaration.members.length + 2] = Observation({
            form: ObservationForm.SubgraphSet,
            target: declaration.target,
            data: abi.encode(
                SubgraphSetQuery({
                    subgraph: "",
                    collection: COLLECTION,
                    filter: string.concat(
                        "contract: \"",
                        Strings.toHexString(declaration.target),
                        "\", role: \"",
                        Strings.toHexString(uint256(declaration.role), 32),
                        "\""
                    ),
                    fields: fields,
                    onDataSource: true
                })
            )
        });
        observations[declaration.members.length + 3] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.getRoleAdmin, (declaration.role))
        });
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

    function isEnumerable(ObservationResult memory result) internal pure returns (bool) {
        return result.success && result.returnData.length >= 32 && abi.decode(result.returnData, (uint256)) != 0;
    }

    function contains(address[] memory set, address account) internal pure returns (bool) {
        for (uint256 i = 0; i < set.length; i++) {
            if (set[i] == account) return true;
        }
        return false;
    }

    function plan(
        address rootSafe,
        bytes32,
        string memory label,
        bytes memory data,
        bytes[] memory,
        ObservationResult[] memory results
    ) external view returns (PlannedCall[] memory) {
        RoleSetDeclaration memory declaration = decode(data);
        ObservationResult memory admin = results[results.length - 1];
        if (!admin.success) {
            revert ObservationReverted(admin.target, admin.data, admin.returnData);
        }
        bytes32 authority = LibEdge.controls(rootSafe, declaration.target, abi.decode(admin.returnData, (bytes32)));
        if (isEnumerable(results[0])) {
            return planWholeSet(authority, label, declaration, results[1]);
        }
        return planPresence(authority, label, declaration, results, subgraphHolders(declaration, results));
    }

    function planWholeSet(
        bytes32 authority,
        string memory label,
        RoleSetDeclaration memory declaration,
        ObservationResult memory result
    ) internal pure returns (PlannedCall[] memory) {
        if (!result.success) {
            revert ObservationReverted(result.target, result.data, result.returnData);
        }
        address[] memory held = abi.decode(result.returnData, (address[]));
        PlannedCall[] memory calls = new PlannedCall[](declaration.members.length + held.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.members.length; i++) {
            if (contains(held, declaration.members[i])) continue;
            calls[cursor++] = grant(authority, label, declaration, declaration.members[i]);
        }
        for (uint256 i = 0; i < held.length; i++) {
            address holder = held[i];
            if (contains(declaration.members, holder)) continue;
            calls[cursor++] = revoke(authority, label, declaration, holder);
        }
        assembly ("memory-safe") {
            mstore(calls, cursor)
        }
        return calls;
    }

    function planPresence(
        bytes32 authority,
        string memory label,
        RoleSetDeclaration memory declaration,
        ObservationResult[] memory results,
        address[] memory held
    ) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory calls = new PlannedCall[](declaration.members.length + held.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.members.length; i++) {
            ObservationResult memory result = results[i + 2];
            if (!result.success) {
                revert ObservationReverted(result.target, result.data, result.returnData);
            }
            if (abi.decode(result.returnData, (bool))) continue;
            calls[cursor++] = grant(authority, label, declaration, declaration.members[i]);
        }
        for (uint256 i = 0; i < held.length; i++) {
            if (contains(declaration.members, held[i])) continue;
            calls[cursor++] = revoke(authority, label, declaration, held[i]);
        }
        assembly ("memory-safe") {
            mstore(calls, cursor)
        }
        return calls;
    }

    /// Subgraph holders still holding the role at the pinned block.
    function subgraphHolders(RoleSetDeclaration memory declaration, ObservationResult[] memory results)
        internal
        view
        returns (address[] memory)
    {
        ObservationResult memory set = results[declaration.members.length + 2];
        if (!set.success) {
            revert ObservationReverted(set.target, set.data, set.returnData);
        }
        bytes32[] memory hints = abi.decode(set.returnData, (bytes32[]));
        address[] memory held = new address[](hints.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < hints.length; i++) {
            address hint = address(uint160(uint256(hints[i])));
            if (listed(held, cursor, hint)) continue;
            // slither-disable-next-line calls-loop
            if (IAccessControl(declaration.target).hasRole(declaration.role, hint)) held[cursor++] = hint;
        }
        assembly ("memory-safe") {
            mstore(held, cursor)
        }
        return held;
    }

    function listed(address[] memory accounts, uint256 count, address account) internal pure returns (bool) {
        for (uint256 i = 0; i < count; i++) {
            if (accounts[i] == account) return true;
        }
        return false;
    }

    function revoke(bytes32 authority, string memory label, RoleSetDeclaration memory declaration, address holder)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: address(0),
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.revokeRole, (declaration.role, holder)),
            description: string.concat(
                "revoke ", declaration.roleName, " on ", label, " from ", Strings.toHexString(holder)
            ),
            uses: LibEdge.two(authority, LibEdge.initialised(declaration.target)),
            creates: new bytes32[](0),
            destroys: LibEdge.one(LibEdge.controls(holder, declaration.target, declaration.role))
        });
    }

    function grant(bytes32 authority, string memory label, RoleSetDeclaration memory declaration, address member)
        internal
        pure
        returns (PlannedCall memory)
    {
        return PlannedCall({
            timelock: address(0),
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.grantRole, (declaration.role, member)),
            description: string.concat(
                "grant ", declaration.roleName, " on ", label, " to ", Strings.toHexString(member)
            ),
            uses: LibEdge.two(authority, LibEdge.initialised(declaration.target)),
            creates: LibEdge.one(LibEdge.controls(member, declaration.target, declaration.role)),
            destroys: new bytes32[](0)
        });
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        RoleSetDeclaration memory declaration = decode(data);
        string memory members = "";
        for (uint256 i = 0; i < declaration.members.length; i++) {
            members = string.concat(members, i == 0 ? "" : ", ", Strings.toHexString(declaration.members[i]));
        }
        return string.concat(declaration.roleName, " on ", label, " held by [", members, "]");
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
