// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable2Step} from "@openzeppelin-contracts-5.7.0/access/Ownable2Step.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, IResourceKind, Observation, ObservationResult, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct TwoStepOwnerDeclaration {
    address target;
    address owner;
}

/// The declared owner must be the account executing the plan so it can accept.
contract TwoStepOwnerResourceKind is IResourceKind {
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
        observations[0] = Observation({target: target, data: abi.encodeCall(Ownable.owner, ())});
        observations[1] = Observation({target: target, data: abi.encodeCall(Ownable2Step.pendingOwner, ())});
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        TwoStepOwnerDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.owner == address(0)) {
            return "zero owner";
        }
        return "";
    }

    function plan(string memory label, bytes memory data, ObservationResult[] memory results)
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
        if (abi.decode(results[0].returnData, (address)) == declaration.owner) {
            return new PlannedCall[](0);
        }
        bool pending = abi.decode(results[1].returnData, (address)) == declaration.owner;
        PlannedCall[] memory calls = new PlannedCall[](pending ? 1 : 2);
        uint256 cursor = 0;
        if (!pending) {
            calls[cursor++] = PlannedCall({
                ordering: CallOrdering.Transfer,
                timelocked: false,
                target: declaration.target,
                data: abi.encodeCall(Ownable.transferOwnership, (declaration.owner)),
                description: describeOwner(label, declaration)
            });
        }
        calls[cursor] = PlannedCall({
            ordering: CallOrdering.Transfer,
            timelocked: false,
            target: declaration.target,
            data: abi.encodeCall(Ownable2Step.acceptOwnership, ()),
            description: string.concat(Strings.toHexString(declaration.owner), " accepts ownership of ", label)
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
