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

/// The clones of a beacon (or, unbeaconed, of an implementation) are declared
/// whole: a clone with code that no declaration names refuses the plan, as a
/// clone cannot be removed.
contract CloneInitialisationResourceKind is IResourceKind {
    /// The subgraph set key of a source's clones.
    bytes32 public constant CLONES = keccak256("clones");

    error UndeclaredClone(address source, address clone);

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
        Observation[] memory observations = new Observation[](2);
        observations[0] = Observation({
            form: ObservationForm.StorageRead, target: declaration.target, data: abi.encode(INITIALIZABLE_STORAGE)
        });
        observations[1] =
            Observation({form: ObservationForm.SubgraphSet, target: source(declaration), data: abi.encode(CLONES)});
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

    function plan(
        address,
        bytes32,
        string memory label,
        bytes memory data,
        bytes[] memory siblings,
        ObservationResult[] memory results
    ) external view returns (PlannedCall[] memory) {
        CloneInitialisationDeclaration memory declaration = decode(data);
        refuseUndeclared(declaration, siblings, results[1]);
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

    function source(CloneInitialisationDeclaration memory declaration) internal pure returns (address) {
        return declaration.beacon == address(0) ? declaration.implementation : declaration.beacon;
    }

    function refuseUndeclared(
        CloneInitialisationDeclaration memory declaration,
        bytes[] memory siblings,
        ObservationResult memory set
    ) internal view {
        if (!set.success) {
            revert ObservationReverted(set.target, set.data, set.returnData);
        }
        bytes32[] memory clones = abi.decode(set.returnData, (bytes32[]));
        for (uint256 i = 0; i < clones.length; i++) {
            address clone = address(uint160(uint256(clones[i])));
            if (clone == declaration.target || clone.code.length == 0) continue;
            bool declared = false;
            for (uint256 j = 0; j < siblings.length && !declared; j++) {
                CloneInitialisationDeclaration memory sibling = decode(siblings[j]);
                declared = sibling.target == clone && source(sibling) == source(declaration);
            }
            if (!declared) revert UndeclaredClone(source(declaration), clone);
        }
    }
}
