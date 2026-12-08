// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {CommonBase} from "forge-std-1.17.0/src/Base.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibConfigRegistryDeploy} from "../../lib/LibConfigRegistryDeploy.sol";
import {ConfigBinding, LibConfigRegistryRegister} from "../../lib/LibConfigRegistryRegister.sol";
import {CallOrdering, IResourceKind, PlannedCall, Resource} from "../../interface/IResourceKind.sol";
import {IConfigRegistryV5} from "../../interface/IConfigRegistryV5.sol";

struct RegistryBindingDeclaration {
    address authority;
    ConfigBinding binding;
}

contract RegistryBindingResourceKind is IResourceKind, CommonBase {
    function resource(RegistryBindingDeclaration memory declaration) external view returns (Resource memory) {
        return Resource({kind: this, label: declaration.binding.name, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "registry-binding";
    }

    function decode(bytes memory data) internal pure returns (RegistryBindingDeclaration memory) {
        return abi.decode(data, (RegistryBindingDeclaration));
    }

    function observe(bytes memory data) external view returns (bytes memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        (bytes memory value, uint256 registeredAt, bytes32 valueTypeHash) = LibConfigRegistryRegister.currentBinding(
            declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name)
        );
        return abi.encode(value, registeredAt, valueTypeHash);
    }

    function check(bytes memory data) external pure returns (string memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        if (declaration.authority == address(0)) {
            return "zero authority";
        }
        bytes memory refusal = LibConfigRegistryRegister.bindingError(declaration.binding);
        if (refusal.length == 0) {
            return "";
        }
        ConfigBinding memory binding = declaration.binding;
        bytes32 refusalHash = keccak256(refusal);
        bytes memory nonCanonicalName =
            abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalName.selector, binding.name);
        if (refusalHash == keccak256(nonCanonicalName)) {
            return "non-canonical name";
        }
        bytes32 hashed = keccak256(bytes(binding.name));
        if (refusalHash == keccak256(abi.encodeWithSelector(IConfigRegistryV5.EmptyValue.selector, hashed))) {
            return "empty value";
        }
        bytes memory nonCanonicalValue =
            abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalValue.selector, binding.value);
        if (refusalHash == keccak256(nonCanonicalValue)) {
            return "non-canonical value";
        }
        return "empty value type";
    }

    function plan(string memory label, bytes memory data) external view returns (PlannedCall[] memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        (bytes memory bound,, bytes32 boundTypeHash) = abi.decode(this.observe(data), (bytes, uint256, bytes32));
        if (LibConfigRegistryRegister.isBound(bound, boundTypeHash, declaration.binding)) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Bind,
            timelocked: false,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: LibConfigRegistryRegister.registerCalldata(
                declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name), declaration.binding
            ),
            description: describeBinding(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeBinding(label, decode(data));
    }

    function describeBinding(string memory label, RegistryBindingDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat(
            "bind ",
            label,
            " under ",
            Strings.toHexString(declaration.authority),
            " as ",
            declaration.binding.valueType,
            " ",
            vm.toString(declaration.binding.value)
        );
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        return string.concat(
            "\"authority\":\"",
            Strings.toChecksumHexString(declaration.authority),
            "\",\"name\":\"",
            Strings.escapeJSON(declaration.binding.name),
            "\",\"valueType\":\"",
            Strings.escapeJSON(declaration.binding.valueType),
            "\",\"value\":\"",
            Strings.toHexString(declaration.binding.value),
            "\""
        );
    }
}
