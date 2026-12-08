// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibOwnerResource} from "./LibOwnerResource.sol";
import {LibRegistryBindingResource} from "./LibRegistryBindingResource.sol";
import {LibBeaconImplementationResource} from "./LibBeaconImplementationResource.sol";
import {LibRoleSetResource} from "./LibRoleSetResource.sol";

enum ResourceKind {
    Owner,
    RegistryBinding,
    BeaconImplementation,
    RoleSet
}

enum CallOrdering {
    Init,
    Bind,
    Grant,
    Revoke,
    Transfer
}

struct Resource {
    ResourceKind kind;
    string label;
    bytes data;
}

struct DeclaredState {
    uint256 chainId;
    Resource[] resources;
}

struct PlannedCall {
    CallOrdering ordering;
    bool timelocked;
    address target;
    bytes data;
    string description;
}

library LibDeclaredState {
    error DeclaredStateWrongChain(uint256 declared, uint256 actual);
    error ResourceCheckFailed(string label, string reason);

    function plan(DeclaredState memory state) internal view returns (PlannedCall[] memory) {
        if (state.chainId != block.chainid) {
            revert DeclaredStateWrongChain(state.chainId, block.chainid);
        }
        PlannedCall[][] memory perResource = new PlannedCall[][](state.resources.length);
        uint256 total = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            check(state.resources[i]);
            perResource[i] = planResource(state.resources[i]);
            total += perResource[i].length;
        }
        PlannedCall[] memory calls = new PlannedCall[](total);
        uint256 cursor = 0;
        for (uint256 i = 0; i < perResource.length; i++) {
            for (uint256 j = 0; j < perResource[i].length; j++) {
                calls[cursor++] = perResource[i][j];
            }
        }
        return calls;
    }

    function check(Resource memory resource) internal pure {
        string memory reason;
        if (resource.kind == ResourceKind.Owner) {
            reason = LibOwnerResource.check(resource.data);
        } else if (resource.kind == ResourceKind.RegistryBinding) {
            reason = LibRegistryBindingResource.check(resource.data);
        } else if (resource.kind == ResourceKind.BeaconImplementation) {
            reason = LibBeaconImplementationResource.check(resource.data);
        } else {
            reason = LibRoleSetResource.check(resource.data);
        }
        if (bytes(reason).length != 0) {
            revert ResourceCheckFailed(resource.label, reason);
        }
    }

    function planResource(Resource memory resource) internal view returns (PlannedCall[] memory) {
        if (resource.kind == ResourceKind.Owner) {
            return LibOwnerResource.plan(resource.label, resource.data);
        } else if (resource.kind == ResourceKind.RegistryBinding) {
            return LibRegistryBindingResource.plan(resource.label, resource.data);
        } else if (resource.kind == ResourceKind.BeaconImplementation) {
            return LibBeaconImplementationResource.plan(resource.label, resource.data);
        }
        return LibRoleSetResource.plan(resource.label, resource.data);
    }

    function emitResource(Vm vm, Resource memory resource) internal pure returns (string memory) {
        string memory fields;
        if (resource.kind == ResourceKind.Owner) {
            fields = LibOwnerResource.emitJson(vm, resource.data);
        } else if (resource.kind == ResourceKind.RegistryBinding) {
            fields = LibRegistryBindingResource.emitJson(vm, resource.data);
        } else if (resource.kind == ResourceKind.BeaconImplementation) {
            fields = LibBeaconImplementationResource.emitJson(vm, resource.data);
        } else {
            fields = LibRoleSetResource.emitJson(vm, resource.data);
        }
        return string.concat(
            "{\"label\":\"", resource.label, "\",\"kind\":\"", kindName(resource.kind), "\",", fields, "}"
        );
    }

    function kindName(ResourceKind kind) internal pure returns (string memory) {
        if (kind == ResourceKind.Owner) return "owner";
        if (kind == ResourceKind.RegistryBinding) return "registry-binding";
        if (kind == ResourceKind.BeaconImplementation) return "beacon-implementation";
        return "role-set";
    }

    function orderingName(CallOrdering ordering) internal pure returns (string memory) {
        if (ordering == CallOrdering.Init) return "init";
        if (ordering == CallOrdering.Bind) return "bind";
        if (ordering == CallOrdering.Grant) return "grant";
        if (ordering == CallOrdering.Revoke) return "revoke";
        return "transfer";
    }

    function expectedStateJson(Vm vm, DeclaredState memory state) internal pure returns (string memory) {
        string memory resources = "";
        for (uint256 i = 0; i < state.resources.length; i++) {
            resources = string.concat(resources, i == 0 ? "" : ",", emitResource(vm, state.resources[i]));
        }
        return string.concat("{\"chainId\":", vm.toString(state.chainId), ",\"resources\":[", resources, "]}");
    }

    function describePlan(Vm vm, PlannedCall[] memory calls) internal pure returns (string memory) {
        if (calls.length == 0) {
            return "no changes";
        }
        string memory out = "";
        for (uint256 i = 0; i < calls.length; i++) {
            out = string.concat(
                out,
                vm.toString(i + 1),
                ". [",
                orderingName(calls[i].ordering),
                calls[i].timelocked ? ", timelocked" : "",
                "] ",
                calls[i].description,
                " (",
                vm.toString(calls[i].target),
                ")\n"
            );
        }
        return out;
    }
}
