// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibConfigRegistryDeploy} from "./LibConfigRegistryDeploy.sol";
import {ConfigBinding, LibConfigRegistryRegister} from "./LibConfigRegistryRegister.sol";
import {CallOrdering, PlannedCall, Resource, ResourceKind} from "./LibDeclaredState.sol";

struct RegistryBindingDeclaration {
    address authority;
    ConfigBinding binding;
}

library LibRegistryBindingResource {
    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function resource(RegistryBindingDeclaration memory declaration) internal pure returns (Resource memory) {
        return Resource({
            kind: ResourceKind.RegistryBinding, label: declaration.binding.name, data: abi.encode(declaration)
        });
    }

    function decode(bytes memory data) internal pure returns (RegistryBindingDeclaration memory) {
        return abi.decode(data, (RegistryBindingDeclaration));
    }

    function observe(RegistryBindingDeclaration memory declaration) internal view returns (bytes memory, bytes32) {
        (bytes memory value,, bytes32 valueTypeHash) = LibConfigRegistryRegister.currentBinding(
            declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name)
        );
        return (value, valueTypeHash);
    }

    function check(bytes memory data) internal pure returns (string memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        if (declaration.authority == address(0)) {
            return "zero authority";
        }
        LibConfigRegistryRegister.checkName(declaration.binding.name);
        if (bytes(declaration.binding.valueType).length == 0) {
            return "empty value type";
        }
        return "";
    }

    function plan(string memory label, bytes memory data) internal view returns (PlannedCall[] memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        (bytes memory bound, bytes32 boundTypeHash) = observe(declaration);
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
            description: describe(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, RegistryBindingDeclaration memory declaration)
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
            VM.toString(declaration.binding.value)
        );
    }

    function emitJson(Vm vm, bytes memory data) internal pure returns (string memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        return string.concat(
            "\"authority\":\"",
            vm.toString(declaration.authority),
            "\",\"name\":\"",
            declaration.binding.name,
            "\",\"valueType\":\"",
            declaration.binding.valueType,
            "\",\"value\":\"",
            vm.toString(declaration.binding.value),
            "\""
        );
    }
}
