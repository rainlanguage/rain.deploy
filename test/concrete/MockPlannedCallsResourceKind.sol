// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {CommonBase} from "forge-std-1.17.0/src/Base.sol";
import {IResourceKind, PlannedCall, Resource} from "../../src/interface/IResourceKind.sol";

/// @title MockPlannedCallsResourceKind
/// @notice A kind whose check reason and planned calls are whatever its
/// resource data says, so the engine can be driven with any ordering class.
contract MockPlannedCallsResourceKind is IResourceKind, CommonBase {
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

    function check(bytes memory data) external pure returns (string memory) {
        (string memory reason,) = abi.decode(data, (string, PlannedCall[]));
        return reason;
    }

    function observe(bytes memory data) external pure returns (bytes memory) {
        return data;
    }

    function plan(string memory, bytes memory data) external pure returns (PlannedCall[] memory) {
        (, PlannedCall[] memory calls) = abi.decode(data, (string, PlannedCall[]));
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(string memory objectKey, bytes memory data) external returns (string memory) {
        (, PlannedCall[] memory calls) = abi.decode(data, (string, PlannedCall[]));
        return vm.serializeUint(objectKey, "calls", calls.length);
    }
}
