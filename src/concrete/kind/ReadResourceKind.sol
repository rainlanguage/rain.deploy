// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    Declared,
    ExpectedCall,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";

struct ReadDeclaration {
    address target;
    bytes data;
    bytes answer;
}

/// A call to an address without code succeeds with empty return data, so an empty answer or a target without code
/// would prove nothing.
contract ReadResourceKind is IResourceKind {
    error ReadTargetNotDeployed(address target);

    uint256 internal constant SELECTOR_LENGTH = 4;

    function resource(string memory label, ReadDeclaration memory declaration) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "read";
    }

    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }

    function decode(bytes memory data) internal pure returns (ReadDeclaration memory) {
        return abi.decode(data, (ReadDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        ReadDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.Expectation,
            target: declaration.target,
            data: abi.encode(ExpectedCall({data: declaration.data, answer: declaration.answer}))
        });
        return observations;
    }

    function check(bytes memory data) external view returns (string memory) {
        ReadDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.data.length < SELECTOR_LENGTH) {
            return "call shorter than a selector";
        }
        if (declaration.answer.length == 0) {
            return "empty answer";
        }
        if (declaration.target.code.length == 0) {
            revert ReadTargetNotDeployed(declaration.target);
        }
        return "";
    }

    function plan(address, bytes32, string memory, bytes memory, bytes[] memory, ObservationResult[] memory)
        external
        pure
        returns (PlannedCall[] memory)
    {
        return new PlannedCall[](0);
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return string.concat(label, " answers ", Strings.toHexString(decode(data).answer));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        ReadDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"data\":\"",
            Strings.toHexString(declaration.data),
            "\",\"answer\":\"",
            Strings.toHexString(declaration.answer),
            "\""
        );
    }
}
