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
import {LibRootSafeReach} from "../../lib/LibRootSafeReach.sol";

struct RoleSetDeclaration {
    address target;
    string roleName;
    bytes32 role;
    address[] members;
}

struct RoleAuthority {
    bytes32 edge;
    address timelock;
}

/// Enumerable targets are read whole; other targets' holders come from the subgraph, confirmed by `hasRole`.
/// Undeclared holders are revoked either way. Calls run as the admin role's holder the root Safe reaches.
contract RoleSetResourceKind is IResourceKind {
    error AdminRoleOutOfReach(address target, bytes32 adminRole);

    string internal constant COLLECTION = "roleGrants";
    string internal constant FIELD_ACCOUNT = "account";

    uint256 internal constant ENUMERABLE = 0;
    uint256 internal constant MEMBERS = 1;
    uint256 internal constant FIRST_MEMBER = 2;
    /// Offsets past the per-member observations.
    uint256 internal constant HOLDERS = 0;
    uint256 internal constant ADMIN = 1;
    uint256 internal constant ADMIN_HOLDERS = 2;
    uint256 internal constant ADMIN_MEMBERS = 3;
    uint256 internal constant AFTER_MEMBERS = 4;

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

    function afterMembers(RoleSetDeclaration memory declaration, uint256 offset) internal pure returns (uint256) {
        return FIRST_MEMBER + declaration.members.length + offset;
    }

    function observe(bytes memory data) external view returns (Observation[] memory) {
        RoleSetDeclaration memory declaration = decode(data);
        bytes32 adminRole = adminRoleOf(declaration);
        Observation[] memory observations = new Observation[](afterMembers(declaration, AFTER_MEMBERS));
        observations[ENUMERABLE] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        });
        observations[MEMBERS] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(AccessControlEnumerable.getRoleMembers, (declaration.role))
        });
        for (uint256 i = 0; i < declaration.members.length; i++) {
            observations[FIRST_MEMBER + i] = Observation({
                form: ObservationForm.StaticCall,
                target: declaration.target,
                data: abi.encodeCall(IAccessControl.hasRole, (declaration.role, declaration.members[i]))
            });
        }
        observations[afterMembers(declaration, HOLDERS)] = Observation({
            form: ObservationForm.SubgraphSet,
            target: declaration.target,
            data: holdersQuery(declaration.target, declaration.role)
        });
        observations[afterMembers(declaration, ADMIN)] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.getRoleAdmin, (declaration.role))
        });
        observations[afterMembers(declaration, ADMIN_HOLDERS)] = Observation({
            form: ObservationForm.SubgraphSet,
            target: declaration.target,
            data: holdersQuery(declaration.target, adminRole)
        });
        observations[afterMembers(declaration, ADMIN_MEMBERS)] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.target,
            data: abi.encodeCall(AccessControlEnumerable.getRoleMembers, (adminRole))
        });
        return observations;
    }

    function holdersQuery(address target, bytes32 role) internal pure returns (bytes memory) {
        string[] memory fields = new string[](1);
        fields[0] = FIELD_ACCOUNT;
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "",
                collection: COLLECTION,
                filter: string.concat(
                    "contract: \"",
                    Strings.toHexString(target),
                    "\", role: \"",
                    Strings.toHexString(uint256(role), 32),
                    "\""
                ),
                fields: fields,
                onDataSource: true
            })
        );
    }

    function adminRoleOf(RoleSetDeclaration memory declaration) internal view returns (bytes32) {
        bytes memory data = abi.encodeCall(IAccessControl.getRoleAdmin, (declaration.role));
        // slither-disable-next-line low-level-calls
        (bool success, bytes memory returnData) = declaration.target.staticcall(data);
        if (!success || returnData.length != 32) {
            revert ObservationReverted(declaration.target, data, returnData);
        }
        return abi.decode(returnData, (bytes32));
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
        adminRoleIn(declaration, results);
        bool enumerable = isEnumerable(results[ENUMERABLE]);
        address[] memory held = enumerable
            ? enumerated(results[MEMBERS])
            : confirmed(declaration.target, declaration.role, results[afterMembers(declaration, HOLDERS)]);
        address[] memory grants = enumerable ? absentFrom(declaration, held) : unheld(declaration, results);
        address[] memory revokes = undeclared(declaration, held);
        if (grants.length + revokes.length == 0) return new PlannedCall[](0);
        return calls(authorityOver(rootSafe, declaration, enumerable, results), label, declaration, grants, revokes);
    }

    function adminRoleIn(RoleSetDeclaration memory declaration, ObservationResult[] memory results)
        internal
        pure
        returns (bytes32)
    {
        ObservationResult memory admin = results[afterMembers(declaration, ADMIN)];
        if (!admin.success) {
            revert ObservationReverted(admin.target, admin.data, admin.returnData);
        }
        return abi.decode(admin.returnData, (bytes32));
    }

    /// The root Safe when it holds the admin role, else the first holder it reaches.
    function authorityOver(
        address rootSafe,
        RoleSetDeclaration memory declaration,
        bool enumerable,
        ObservationResult[] memory results
    ) internal view returns (RoleAuthority memory) {
        bytes32 adminRole = adminRoleIn(declaration, results);
        address holder = rootSafe;
        if (!IAccessControl(declaration.target).hasRole(adminRole, rootSafe)) {
            holder = reached(
                rootSafe,
                declaration.target,
                adminRole,
                enumerable
                    ? enumerated(results[afterMembers(declaration, ADMIN_MEMBERS)])
                    : confirmed(declaration.target, adminRole, results[afterMembers(declaration, ADMIN_HOLDERS)])
            );
        }
        return RoleAuthority({
            edge: LibEdge.controls(holder, declaration.target, adminRole),
            timelock: LibRootSafeReach.timelock(rootSafe, declaration.target, holder)
        });
    }

    function reached(address rootSafe, address target, bytes32 adminRole, address[] memory holders)
        internal
        view
        returns (address)
    {
        for (uint256 i = 0; i < holders.length; i++) {
            // slither-disable-next-line calls-loop
            if (LibRootSafeReach.reaches(rootSafe, holders[i])) return holders[i];
        }
        revert AdminRoleOutOfReach(target, adminRole);
    }

    function calls(
        RoleAuthority memory authority,
        string memory label,
        RoleSetDeclaration memory declaration,
        address[] memory grants,
        address[] memory revokes
    ) internal pure returns (PlannedCall[] memory) {
        PlannedCall[] memory planned = new PlannedCall[](grants.length + revokes.length);
        for (uint256 i = 0; i < grants.length; i++) {
            planned[i] = grant(authority, label, declaration, grants[i]);
        }
        for (uint256 i = 0; i < revokes.length; i++) {
            planned[grants.length + i] = revoke(authority, label, declaration, revokes[i]);
        }
        return planned;
    }

    function enumerated(ObservationResult memory result) internal pure returns (address[] memory) {
        if (!result.success) {
            revert ObservationReverted(result.target, result.data, result.returnData);
        }
        return abi.decode(result.returnData, (address[]));
    }

    /// Subgraph holders still holding `role` at the pinned block.
    function confirmed(address target, bytes32 role, ObservationResult memory set)
        internal
        view
        returns (address[] memory)
    {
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
            if (IAccessControl(target).hasRole(role, hint)) held[cursor++] = hint;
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

    function absentFrom(RoleSetDeclaration memory declaration, address[] memory held)
        internal
        pure
        returns (address[] memory)
    {
        address[] memory absent = new address[](declaration.members.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.members.length; i++) {
            if (!contains(held, declaration.members[i])) absent[cursor++] = declaration.members[i];
        }
        assembly ("memory-safe") {
            mstore(absent, cursor)
        }
        return absent;
    }

    function unheld(RoleSetDeclaration memory declaration, ObservationResult[] memory results)
        internal
        pure
        returns (address[] memory)
    {
        address[] memory absent = new address[](declaration.members.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.members.length; i++) {
            ObservationResult memory result = results[FIRST_MEMBER + i];
            if (!result.success) {
                revert ObservationReverted(result.target, result.data, result.returnData);
            }
            if (!abi.decode(result.returnData, (bool))) absent[cursor++] = declaration.members[i];
        }
        assembly ("memory-safe") {
            mstore(absent, cursor)
        }
        return absent;
    }

    function undeclared(RoleSetDeclaration memory declaration, address[] memory held)
        internal
        pure
        returns (address[] memory)
    {
        address[] memory extra = new address[](held.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < held.length; i++) {
            if (!contains(declaration.members, held[i])) extra[cursor++] = held[i];
        }
        assembly ("memory-safe") {
            mstore(extra, cursor)
        }
        return extra;
    }

    function revoke(
        RoleAuthority memory authority,
        string memory label,
        RoleSetDeclaration memory declaration,
        address holder
    ) internal pure returns (PlannedCall memory) {
        return PlannedCall({
            timelock: authority.timelock,
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.revokeRole, (declaration.role, holder)),
            description: string.concat(
                "revoke ", declaration.roleName, " on ", label, " from ", Strings.toHexString(holder)
            ),
            uses: LibEdge.two(authority.edge, LibEdge.initialised(declaration.target)),
            creates: new bytes32[](0),
            destroys: LibEdge.one(LibEdge.controls(holder, declaration.target, declaration.role))
        });
    }

    function grant(
        RoleAuthority memory authority,
        string memory label,
        RoleSetDeclaration memory declaration,
        address member
    ) internal pure returns (PlannedCall memory) {
        return PlannedCall({
            timelock: authority.timelock,
            target: declaration.target,
            data: abi.encodeCall(IAccessControl.grantRole, (declaration.role, member)),
            description: string.concat(
                "grant ", declaration.roleName, " on ", label, " to ", Strings.toHexString(member)
            ),
            uses: LibEdge.two(authority.edge, LibEdge.initialised(declaration.target)),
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
