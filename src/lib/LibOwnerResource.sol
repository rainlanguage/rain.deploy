// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, PlannedCall, Resource, ResourceKind} from "./LibDeclaredState.sol";

struct OwnerDeclaration {
    address target;
    address owner;
}

library LibOwnerResource {
    function resource(string memory label, OwnerDeclaration memory declaration)
        internal
        pure
        returns (Resource memory)
    {
        return Resource({kind: ResourceKind.Owner, label: label, data: abi.encode(declaration)});
    }

    function decode(bytes memory data) internal pure returns (OwnerDeclaration memory) {
        return abi.decode(data, (OwnerDeclaration));
    }

    function observe(OwnerDeclaration memory declaration) internal view returns (address) {
        return Ownable(declaration.target).owner();
    }

    function check(bytes memory data) internal pure returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.owner == address(0)) {
            return "zero owner";
        }
        return "";
    }

    function plan(string memory label, bytes memory data) internal view returns (PlannedCall[] memory) {
        OwnerDeclaration memory declaration = decode(data);
        if (observe(declaration) == declaration.owner) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Transfer,
            timelocked: false,
            target: declaration.target,
            data: abi.encodeCall(Ownable.transferOwnership, (declaration.owner)),
            description: describe(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, OwnerDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("transfer ownership of ", label, " to ", Strings.toHexString(declaration.owner));
    }

    function emitJson(Vm vm, bytes memory data) internal pure returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        return string.concat(
            "\"target\":\"", vm.toString(declaration.target), "\",\"owner\":\"", vm.toString(declaration.owner), "\""
        );
    }
}
