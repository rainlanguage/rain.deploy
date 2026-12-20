// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// Chain state that planned calls depend on. An edge type describes chain state, never ordering.
library LibEdge {
    bytes32 internal constant OWNER = keccak256("owner");
    bytes32 internal constant PENDING_OWNER = keccak256("pendingOwner");
    bytes32 internal constant REGISTRY_BIND = keccak256("registryBind");
    bytes32 internal constant SAFE_OWNER = keccak256("safeOwner");
    bytes32 internal constant SAFE_MODULE = keccak256("safeModule");

    /// `principal` may exercise `capability` on `target`. A role's capability is the role itself.
    function controls(address principal, address target, bytes32 capability) internal pure returns (bytes32) {
        return keccak256(abi.encode(uint256(0), principal, target, capability));
    }

    function beaconImplementation(address beacon, address implementation) internal pure returns (bytes32) {
        return keccak256(abi.encode(uint256(1), beacon, implementation));
    }

    function initialised(address target) internal pure returns (bytes32) {
        return keccak256(abi.encode(uint256(2), target));
    }

    function one(bytes32 edge) internal pure returns (bytes32[] memory) {
        bytes32[] memory edges = new bytes32[](1);
        edges[0] = edge;
        return edges;
    }

    function two(bytes32 first, bytes32 second) internal pure returns (bytes32[] memory) {
        bytes32[] memory edges = new bytes32[](2);
        edges[0] = first;
        edges[1] = second;
        return edges;
    }
}
