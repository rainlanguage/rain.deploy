// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {CommonBase} from "forge-std-1.17.0/src/Base.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {CallOrdering, IResourceKind, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct OwnerDeclaration {
    address target;
    address owner;
}

contract OwnerResourceKind is IResourceKind, CommonBase {
    function resource(string memory label, OwnerDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "owner";
    }

    function decode(bytes memory data) internal pure returns (OwnerDeclaration memory) {
        return abi.decode(data, (OwnerDeclaration));
    }

    function observe(bytes memory data) external view returns (bytes memory) {
        return abi.encode(observeOwner(decode(data)));
    }

    function observeOwner(OwnerDeclaration memory declaration) internal view returns (address) {
        return Ownable(declaration.target).owner();
    }

    function check(bytes memory data) external pure returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        if (declaration.target == address(0)) {
            return "zero target";
        }
        if (declaration.owner == address(0)) {
            return "zero owner";
        }
        return "";
    }

    function plan(string memory label, bytes memory data) external view returns (PlannedCall[] memory) {
        OwnerDeclaration memory declaration = decode(data);
        if (observeOwner(declaration) == declaration.owner) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Transfer,
            timelocked: false,
            target: declaration.target,
            data: abi.encodeCall(Ownable.transferOwnership, (declaration.owner)),
            description: describeOwner(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeOwner(label, decode(data));
    }

    function describeOwner(string memory label, OwnerDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("transfer ownership of ", label, " to ", Strings.toHexString(declaration.owner));
    }

    function emitJson(string memory objectKey, bytes memory data) external returns (string memory) {
        OwnerDeclaration memory declaration = decode(data);
        string memory json = vm.serializeAddress(objectKey, "target", declaration.target);
        json = vm.serializeAddress(objectKey, "owner", declaration.owner);
        return json;
    }
}
