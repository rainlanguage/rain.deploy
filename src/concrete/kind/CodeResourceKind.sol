// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IResourceKind, Observation, ObservationResult, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct CodeDeclaration {
    address target;
    bytes32 codehash;
}

/// Code cannot be changed by a bundle, so a mismatch refuses the plan.
contract CodeResourceKind is IResourceKind {
    error CodeNotDeployed(address target);
    error CodehashMismatch(address target, bytes32 expected, bytes32 actual);

    function resource(string memory label, CodeDeclaration memory declaration) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "code";
    }

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function declaredSafe(bytes memory) external pure returns (address) {
        return address(0);
    }

    function decode(bytes memory data) internal pure returns (CodeDeclaration memory) {
        return abi.decode(data, (CodeDeclaration));
    }

    function observe(bytes memory) external pure returns (Observation[] memory) {
        return new Observation[](0);
    }

    function check(bytes memory data) external view returns (string memory) {
        CodeDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.codehash == bytes32(0)) {
            return "zero codehash";
        }
        if (declaration.target.code.length == 0) {
            revert CodeNotDeployed(declaration.target);
        }
        bytes32 actual = declaration.target.codehash;
        if (actual != declaration.codehash) {
            revert CodehashMismatch(declaration.target, declaration.codehash, actual);
        }
        return "";
    }

    function plan(address, string memory, bytes memory, ObservationResult[] memory)
        external
        pure
        returns (PlannedCall[] memory)
    {
        return new PlannedCall[](0);
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return string.concat("code hash of ", label, " is ", Strings.toHexString(uint256(decode(data).codehash), 32));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        CodeDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"codehash\":\"",
            Strings.toHexString(uint256(declaration.codehash), 32),
            "\""
        );
    }
}
