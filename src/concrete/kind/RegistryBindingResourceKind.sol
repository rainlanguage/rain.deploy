// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibConfigRegistryDeploy} from "../../generated/LibConfigRegistryDeploy.sol";
import {LibConfigRegistry} from "../../lib/LibConfigRegistry.sol";
import {BindingRefusal, ConfigBinding, LibConfigRegistryRegister} from "../../lib/LibConfigRegistryRegister.sol";
import {IConfigRegistryV5} from "../../interface/IConfigRegistryV5.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SubgraphSetQuery
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";

struct RegistryBindingDeclaration {
    address authority;
    ConfigBinding binding;
}

/// The authority's bindings are declared whole: a name bound under it that no
/// declared binding names refuses the plan, as a binding cannot be removed.
contract RegistryBindingResourceKind is IResourceKind {
    string internal constant COLLECTION = "configBindings";
    string internal constant FIELD_NAME = "name";

    error UndeclaredBinding(address authority, bytes32 nameHash);

    function resource(RegistryBindingDeclaration memory declaration) external view returns (Resource memory) {
        return Resource({kind: this, label: declaration.binding.name, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "registry-binding";
    }

    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }

    function decode(bytes memory data) internal pure returns (RegistryBindingDeclaration memory) {
        return abi.decode(data, (RegistryBindingDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        Observation[] memory observations = new Observation[](2);
        observations[0] = Observation({
            form: ObservationForm.StaticCall,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: abi.encodeCall(
                IConfigRegistryV5.getV5,
                (declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name))
            )
        });
        string[] memory fields = new string[](1);
        fields[0] = FIELD_NAME;
        observations[1] = Observation({
            form: ObservationForm.SubgraphSet,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: abi.encode(
                SubgraphSetQuery({
                    subgraph: "",
                    collection: COLLECTION,
                    filter: string.concat(
                        "registry: \"",
                        Strings.toHexString(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS),
                        "\", authority: \"",
                        Strings.toHexString(declaration.authority),
                        "\""
                    ),
                    fields: fields,
                    onDataSource: false
                })
            )
        });
        return observations;
    }

    function check(bytes memory data) external view returns (string memory) {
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
        LibConfigRegistry.checkCodeHash();
        return "";
    }

    function plan(
        address rootSafe,
        bytes32,
        string memory label,
        bytes memory data,
        bytes[] memory siblings,
        ObservationResult[] memory results
    ) external view returns (PlannedCall[] memory) {
        RegistryBindingDeclaration memory declaration = decode(data);
        bytes32 nameHash = LibConfigRegistryRegister.nameHash(declaration.binding.name);
        refuseUndeclared(declaration, siblings, results[1]);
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
            timelock: address(0),
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: LibConfigRegistryRegister.registerCalldata(
                declaration.authority, LibConfigRegistryRegister.nameHash(declaration.binding.name), declaration.binding
            ),
            description: describeBinding(label, declaration),
            uses: bindingUses(rootSafe, declaration),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        return calls;
    }

    function refuseUndeclared(
        RegistryBindingDeclaration memory declaration,
        bytes[] memory siblings,
        ObservationResult memory set
    ) internal view {
        if (!set.success) {
            revert ObservationReverted(set.target, set.data, set.returnData);
        }
        bytes32[] memory bound = abi.decode(set.returnData, (bytes32[]));
        for (uint256 i = 0; i < bound.length; i++) {
            if (declaresName(declaration, siblings, bound[i])) continue;
            // slither-disable-next-line calls-loop,low-level-calls
            (bool success,) = LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS
                .staticcall(abi.encodeCall(IConfigRegistryV5.getV5, (declaration.authority, bound[i])));
            if (success) revert UndeclaredBinding(declaration.authority, bound[i]);
        }
    }

    function declaresName(RegistryBindingDeclaration memory declaration, bytes[] memory siblings, bytes32 nameHash)
        internal
        pure
        returns (bool)
    {
        if (LibConfigRegistryRegister.nameHash(declaration.binding.name) == nameHash) return true;
        for (uint256 i = 0; i < siblings.length; i++) {
            RegistryBindingDeclaration memory sibling = decode(siblings[i]);
            if (
                sibling.authority == declaration.authority
                    && LibConfigRegistryRegister.nameHash(sibling.binding.name) == nameHash
            ) return true;
        }
        return false;
    }

    /// The bind authority, and an address value's initialisation.
    function bindingUses(address rootSafe, RegistryBindingDeclaration memory declaration)
        internal
        pure
        returns (bytes32[] memory)
    {
        bytes32 authority = LibEdge.controls(rootSafe, declaration.authority, LibEdge.REGISTRY_BIND);
        if (keccak256(bytes(declaration.binding.valueType)) != keccak256("address")) return LibEdge.one(authority);
        return LibEdge.two(authority, LibEdge.initialised(abi.decode(declaration.binding.value, (address))));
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
