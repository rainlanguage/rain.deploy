// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../src/interface/IResourceKind.sol";

/// @title MockPlannedCallsResourceKind
/// @notice A kind whose check reason and planned calls are whatever its
/// resource data says, so the engine can be driven with any edges.
contract MockPlannedCallsResourceKind is IResourceKind {
    function resource(string memory label, string memory reason, PlannedCall[] memory calls)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(reason, calls)});
    }

    function name() external pure returns (string memory) {
        return "mock-planned-calls";
    }

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function check(bytes memory data) external pure returns (string memory) {
        (string memory reason,) = abi.decode(data, (string, PlannedCall[]));
        return reason;
    }

    function observe(bytes memory) external pure returns (Observation[] memory) {
        return new Observation[](0);
    }

    function plan(address, string memory, bytes memory data, ObservationResult[] memory)
        external
        pure
        returns (PlannedCall[] memory)
    {
        (, PlannedCall[] memory calls) = abi.decode(data, (string, PlannedCall[]));
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        (, PlannedCall[] memory calls) = abi.decode(data, (string, PlannedCall[]));
        return string.concat("\"calls\":", Strings.toString(calls.length));
    }
}
