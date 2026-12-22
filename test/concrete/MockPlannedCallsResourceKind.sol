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
/// @notice A kind whose check reason, planned calls, declared timelock and declared Safe are
/// whatever its resource data says, so the engine can be driven with any edges.
contract MockPlannedCallsResourceKind is IResourceKind {
    function resource(string memory label, string memory reason, PlannedCall[] memory calls)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(reason, calls, address(0), address(0))});
    }

    function declaring(string memory label, address timelock) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode("", new PlannedCall[](0), timelock, address(0))});
    }

    function declaringSafe(string memory label, address safe) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode("", new PlannedCall[](0), address(0), safe)});
    }

    function decode(bytes memory data) internal pure returns (string memory, PlannedCall[] memory, address, address) {
        return abi.decode(data, (string, PlannedCall[], address, address));
    }

    function name() external pure returns (string memory) {
        return "mock-planned-calls";
    }

    function declaredTimelock(bytes memory data) external pure returns (address) {
        (,, address timelock,) = decode(data);
        return timelock;
    }

    function declaredSafe(bytes memory data) external pure returns (address) {
        (,,, address safe) = decode(data);
        return safe;
    }

    function check(bytes memory data) external pure returns (string memory) {
        (string memory reason,,,) = decode(data);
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
        (, PlannedCall[] memory calls,,) = decode(data);
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        (, PlannedCall[] memory calls,,) = decode(data);
        return string.concat("\"calls\":", Strings.toString(calls.length));
    }
}
