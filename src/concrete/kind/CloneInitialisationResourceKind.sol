// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";

/// `beacon` and `implementation` are zero for a clone that is not a beacon proxy.
struct CloneInitialisationDeclaration {
    address target;
    address beacon;
    address implementation;
    bytes initializeCall;
}

// OZ Initializable's ERC-7201 slot; `_initialized` is its low uint64.
bytes32 constant INITIALIZABLE_STORAGE = 0xf0c57e16840df040f15088dc2f81fe391c3923bec73e23a9662efc9c229c6a00;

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

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function declaredSafe(bytes memory) external pure returns (address) {
        return address(0);
    }

    function decode(bytes memory data) internal pure returns (CloneInitialisationDeclaration memory) {
        return abi.decode(data, (CloneInitialisationDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        CloneInitialisationDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.StorageRead, target: declaration.target, data: abi.encode(INITIALIZABLE_STORAGE)
        });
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

    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        CloneInitialisationDeclaration memory declaration = decode(data);
        if (uint64(uint256(abi.decode(results[0].returnData, (bytes32)))) != 0) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: declaration.target,
            data: declaration.initializeCall,
            description: describeInit(label, declaration),
            uses: declaration.beacon == address(0)
                ? new bytes32[](0)
                : LibEdge.one(LibEdge.beaconImplementation(declaration.beacon, declaration.implementation)),
            creates: LibEdge.one(LibEdge.initialised(declaration.target)),
            destroys: new bytes32[](0)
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
            "\",\"beacon\":\"",
            Strings.toChecksumHexString(declaration.beacon),
            "\",\"implementation\":\"",
            Strings.toChecksumHexString(declaration.implementation),
            "\",\"initializeCall\":\"",
            Strings.toHexString(declaration.initializeCall),
            "\""
        );
    }
}
