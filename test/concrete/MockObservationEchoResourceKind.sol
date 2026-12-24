// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    Declared,
    IResourceKind,
    Observation,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../src/interface/IResourceKind.sol";

/// @title MockObservationEchoResourceKind
/// @notice Observes the calls its resource data lists and plans one call
/// per result carrying `abi.encode(rootSafe, data, success, returnData)`, so a
/// test can see exactly which root Safe and results the engine planned from.
contract MockObservationEchoResourceKind is IResourceKind {
    function resource(string memory label, Observation[] memory observations) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode(observations)});
    }

    function name() external pure returns (string memory) {
        return "mock-observation-echo";
    }

    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }

    function check(bytes memory) external pure returns (string memory) {
        return "";
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        return abi.decode(data, (Observation[]));
    }

    function plan(
        address rootSafe,
        bytes32 expectedStateHash,
        string memory label,
        bytes memory,
        bytes[] memory,
        ObservationResult[] memory results
    ) external pure returns (PlannedCall[] memory) {
        PlannedCall[] memory calls = new PlannedCall[](results.length);
        for (uint256 i = 0; i < results.length; i++) {
            calls[i] = PlannedCall({
                timelock: address(0),
                target: results[i].target,
                data: abi.encode(
                    rootSafe, expectedStateHash, results[i].data, results[i].success, results[i].returnData
                ),
                description: label,
                uses: new bytes32[](0),
                creates: new bytes32[](0),
                destroys: new bytes32[](0)
            });
        }
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(bytes memory) external pure returns (string memory) {
        return "";
    }
}
