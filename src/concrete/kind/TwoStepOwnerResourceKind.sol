// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable2Step} from "@openzeppelin-contracts-5.7.0/access/Ownable2Step.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SafetyRule
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";
import {LibSafetyRule} from "../../lib/LibSafetyRule.sol";

struct TwoStepOwnerDeclaration {
    address target;
    address owner;
}

/// The root Safe executes the plan: it transfers while it owns `target` and
/// accepts while it is the pending owner. A transfer pending to any other
/// owner is in state; it awaits that owner's accept.
contract TwoStepOwnerResourceKind is IResourceKind {
    error OwnerOutOfReach(address target, address owner);

    function resource(string memory label, TwoStepOwnerDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "two-step-owner";
    }

    function decode(bytes memory data) internal pure returns (TwoStepOwnerDeclaration memory) {
        return abi.decode(data, (TwoStepOwnerDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        address target = decode(data).target;
        Observation[] memory observations = new Observation[](2);
        observations[0] =
            Observation({form: ObservationForm.StaticCall, target: target, data: abi.encodeCall(Ownable.owner, ())});
        observations[1] = Observation({
            form: ObservationForm.StaticCall, target: target, data: abi.encodeCall(Ownable2Step.pendingOwner, ())
        });
        return observations;
    }

    function check(SafetyRule[] memory rules, Resource[] memory, bytes memory data)
        external
        view
        returns (string memory)
    {
        TwoStepOwnerDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.owner == address(0)) {
            return "zero owner";
        }
        string memory reason = LibSafetyRule.checkNoDeployKey(rules, LibSafetyRule.one(declaration.owner));
        if (bytes(reason).length != 0) {
            return reason;
        }
        return LibSafetyRule.checkAuthorityIsSafe(rules, LibSafetyRule.one(declaration.owner));
    }

    function plan(address rootSafe, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        TwoStepOwnerDeclaration memory declaration = decode(data);
        for (uint256 i = 0; i < results.length; i++) {
            if (!results[i].success) {
                revert ObservationReverted(results[i].target, results[i].data, results[i].returnData);
            }
        }
        address owner = abi.decode(results[0].returnData, (address));
        if (owner == declaration.owner) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        if (abi.decode(results[1].returnData, (address)) == declaration.owner) {
            if (declaration.owner != rootSafe) {
                return new PlannedCall[](0);
            }
            calls[0] = PlannedCall({
                timelock: address(0),
                target: declaration.target,
                data: abi.encodeCall(Ownable2Step.acceptOwnership, ()),
                description: string.concat(Strings.toHexString(declaration.owner), " accepts ownership of ", label),
                uses: LibEdge.one(LibEdge.controls(rootSafe, declaration.target, LibEdge.PENDING_OWNER)),
                creates: LibEdge.one(LibEdge.controls(rootSafe, declaration.target, LibEdge.OWNER)),
                destroys: LibEdge.one(LibEdge.controls(rootSafe, declaration.target, LibEdge.PENDING_OWNER))
            });
            return calls;
        }
        if (owner != rootSafe) {
            revert OwnerOutOfReach(declaration.target, owner);
        }
        calls[0] = PlannedCall({
            timelock: address(0),
            target: declaration.target,
            data: abi.encodeCall(Ownable.transferOwnership, (declaration.owner)),
            description: describeOwner(label, declaration),
            uses: LibEdge.one(LibEdge.controls(rootSafe, declaration.target, LibEdge.OWNER)),
            creates: LibEdge.one(LibEdge.controls(declaration.owner, declaration.target, LibEdge.PENDING_OWNER)),
            destroys: new bytes32[](0)
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeOwner(label, decode(data));
    }

    function describeOwner(string memory label, TwoStepOwnerDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("transfer ownership of ", label, " to ", Strings.toHexString(declaration.owner));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        TwoStepOwnerDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"",
            Strings.toChecksumHexString(declaration.target),
            "\",\"owner\":\"",
            Strings.toChecksumHexString(declaration.owner),
            "\""
        );
    }
}
