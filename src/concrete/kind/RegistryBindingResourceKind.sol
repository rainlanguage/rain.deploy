// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibConfigRegistryDeploy} from "../../generated/LibConfigRegistryDeploy.sol";
import {BindingRefusal, ConfigBinding, LibConfigRegistryRegister} from "../../lib/LibConfigRegistryRegister.sol";
import {IConfigRegistryV5} from "../../interface/IConfigRegistryV5.sol";
import {
    CallOrdering,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";

struct RegistryBindingDeclaration {
    address authority;
    ConfigBinding binding;
}

contract RegistryBindingResourceKind is IResourceKind {
    function resource(RegistryBindingDeclaration memory declaration) external view returns (Resource memory) {
        return Resource({kind: this, label: declaration.binding.name, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "registry-binding";
    }

    function decode(bytes memory data) internal pure returns (RegistryBindingDeclaration memory) {
        return abi.decode(data, (RegistryBindingDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](1);
        observations[0] = Observation({
            form: ObservationForm.StaticCall,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: abi.encodeCall(
                IConfigRegistryV5.getV5,
                (declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name))
            )
        });
        return observations;
    }

    function check(bytes memory data) external pure returns (string memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        if (declaration.authority == address(0)) {
            return "zero authority";
        }
        BindingRefusal refusal = LibConfigRegistryRegister.bindingRefusal(declaration.binding);
        if (refusal == BindingRefusal.NonCanonicalName) {
            return "non-canonical name";
        }
        if (refusal == BindingRefusal.EmptyValue) {
            return "empty value";
        }
        if (refusal == BindingRefusal.NonCanonicalValue) {
            return "non-canonical value";
        }
        if (refusal == BindingRefusal.EmptyValueType) {
            return "empty value type";
        }
        return "";
    }

    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        RegistryBindingDeclaration memory declaration = decode(data);
        bytes32 nameHash = LibConfigRegistryRegister.nameHash(declaration.binding.name);
        if (results[0].success) {
            (bytes memory bound,, bytes32 boundTypeHash) = abi.decode(results[0].returnData, (bytes, uint256, bytes32));
            if (LibConfigRegistryRegister.isBound(bound, boundTypeHash, declaration.binding)) {
                return new PlannedCall[](0);
            }
        } else if (
            keccak256(results[0].returnData)
                != keccak256(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector, declaration.authority, nameHash
                    )
                )
        ) {
            revert ObservationReverted(results[0].target, results[0].data, results[0].returnData);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Reference,
            timelock: address(0),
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
            Strings.toHexString(declaration.binding.value)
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
