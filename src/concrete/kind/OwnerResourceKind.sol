// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";
import {LibRootSafeReach} from "../../lib/LibRootSafeReach.sol";

struct OwnerDeclaration {
    address target;
    address owner;
}

contract OwnerResourceKind is IResourceKind {
    function resource(string memory label, OwnerDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "owner";
    }

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function declaredSafe(bytes memory) external pure returns (address) {
        return address(0);
    }

    function decode(bytes memory data) internal pure returns (OwnerDeclaration memory) {
        return abi.decode(data, (OwnerDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.StaticCall, target: decode(data).target, data: abi.encodeCall(Ownable.owner, ())
        });
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.owner == address(0)) {
            return "zero owner";
        }
        return "";
    }

    function plan(address rootSafe, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        view
        returns (PlannedCall[] memory)
    {
        OwnerDeclaration memory declaration = decode(data);
        if (!results[0].success) {
            revert ObservationReverted(results[0].target, results[0].data, results[0].returnData);
        }
        address holder = abi.decode(results[0].returnData, (address));
        if (holder == declaration.owner) {
            return new PlannedCall[](0);
        }
        bytes32 authority = LibEdge.controls(holder, declaration.target, LibEdge.OWNER);
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: LibRootSafeReach.timelock(rootSafe, declaration.target, holder),
            target: declaration.target,
            data: abi.encodeCall(Ownable.transferOwnership, (declaration.owner)),
            description: describeOwner(label, declaration),
            uses: LibEdge.one(authority),
            creates: LibEdge.one(LibEdge.controls(declaration.owner, declaration.target, LibEdge.OWNER)),
            destroys: LibEdge.one(authority)
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeOwner(label, decode(data));
    }

    function describeOwner(string memory label, OwnerDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("transfer ownership of ", label, " to ", Strings.toHexString(declaration.owner));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"owner\":\"",
            Strings.toChecksumHexString(declaration.owner),
            "\""
        );
    }
}
