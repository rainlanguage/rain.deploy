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

/// @title MockSiblingsEchoResourceKind
/// @notice Observes nothing and plans one call carrying `abi.encode(siblings)`.
contract MockSiblingsEchoResourceKind is IResourceKind {
    function resource(string memory label, bytes memory data) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: data});
    }

    function name() external pure returns (string memory) {
        return "mock-siblings-echo";
    }

    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }

    function check(bytes memory) external pure returns (string memory) {
        return "";
    }

    function observe(bytes memory) external pure returns (Observation[] memory) {
        return new Observation[](0);
    }

    function plan(
        address,
        bytes32,
        string memory label,
        bytes memory,
        bytes[] memory siblings,
        ObservationResult[] memory
    ) external pure returns (PlannedCall[] memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: address(0x51B),
            data: abi.encode(siblings),
            description: label,
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(bytes memory) external pure returns (string memory) {
        return "";
    }
}
