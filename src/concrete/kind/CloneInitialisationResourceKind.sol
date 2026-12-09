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

/// `initialisedResult` is `abi.encode(bool success, bytes returnData)` of
/// `probeCall` on an initialised target.
struct CloneInitialisationDeclaration {
    address target;
    bytes initializeCall;
    bytes probeCall;
    bytes initialisedResult;
}

contract CloneInitialisationResourceKind is IResourceKind {
    function resource(string memory label, CloneInitialisationDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "clone-initialisation";
    }

    function decode(bytes memory data) internal pure returns (CloneInitialisationDeclaration memory) {
        return abi.decode(data, (CloneInitialisationDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        CloneInitialisationDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({target: declaration.target, data: declaration.probeCall});
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        CloneInitialisationDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.initializeCall.length < 4) {
            return "no initialize call";
        }
        if (declaration.probeCall.length < 4) {
            return "no probe call";
        }
        return "";
    }

    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        CloneInitialisationDeclaration memory declaration = decode(data);
        if (
            keccak256(abi.encode(results[0].success, results[0].returnData)) == keccak256(declaration.initialisedResult)
        ) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Init,
            timelock: address(0),
            target: declaration.target,
            data: declaration.initializeCall,
            description: describeInit(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeInit(label, decode(data));
    }

    function describeInit(string memory label, CloneInitialisationDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("initialise ", label, " at ", Strings.toHexString(declaration.target));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        CloneInitialisationDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"initializeCall\":\"",
            Strings.toHexString(declaration.initializeCall),
            "\",\"probeCall\":\"",
            Strings.toHexString(declaration.probeCall),
            "\",\"initialisedResult\":\"",
            Strings.toHexString(declaration.initialisedResult),
            "\""
        );
    }
}
