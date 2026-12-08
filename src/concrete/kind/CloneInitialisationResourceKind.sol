// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Initializable} from "@openzeppelin-contracts-5.7.0/proxy/utils/Initializable.sol";
import {CallOrdering, IResourceKind, Observation, ObservationResult, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct CloneInitialisationDeclaration {
    address target;
    bytes initializeCall;
}

/// Observes by staticcalling the initialize call itself: an initialised clone
/// reverts `InvalidInitialization`, an uninitialised one reverts with no data
/// on its first write under staticcall.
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
        observations[0] = Observation({target: declaration.target, data: declaration.initializeCall});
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
        return "";
    }

    function plan(string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        CloneInitialisationDeclaration memory declaration = decode(data);
        ObservationResult memory result = results[0];
        if (!result.success) {
            if (keccak256(result.returnData) == keccak256(abi.encodeWithSelector(Initializable.InvalidInitialization.selector))) {
                return new PlannedCall[](0);
            }
            if (result.returnData.length == 0) {
                PlannedCall[] memory calls = new PlannedCall[](1);
                calls[0] = PlannedCall({
                    ordering: CallOrdering.Init,
                    timelocked: false,
                    target: declaration.target,
                    data: declaration.initializeCall,
                    description: describeInit(label, declaration)
                });
                return calls;
            }
        }
        revert ObservationReverted(result.target, result.data, result.returnData);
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
            "\""
        );
    }
}
