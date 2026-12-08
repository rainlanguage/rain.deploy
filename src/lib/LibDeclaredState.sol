// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {CallOrdering, PlannedCall, Resource} from "../interface/IResourceKind.sol";

struct DeclaredState {
    uint256 chainId;
    Resource[] resources;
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
            perResource[i] = state.resources[i].kind.plan(state.resources[i].label, state.resources[i].data);
            total += perResource[i].length;
        }
        PlannedCall[] memory calls = new PlannedCall[](total);
        uint256 cursor = 0;
        for (uint256 ordering = 0; ordering <= uint256(type(CallOrdering).max); ordering++) {
            for (uint256 i = 0; i < perResource.length; i++) {
                for (uint256 j = 0; j < perResource[i].length; j++) {
                    if (uint256(perResource[i][j].ordering) == ordering) {
                        calls[cursor++] = perResource[i][j];
                    }
                }
            }
        }
        return calls;
    }

    function check(Resource memory resource) internal view {
        string memory reason = resource.kind.check(resource.data);
        if (bytes(reason).length != 0) {
            revert ResourceCheckFailed(resource.label, reason);
        }
    }

    function orderingName(CallOrdering ordering) internal pure returns (string memory) {
        if (ordering == CallOrdering.Init) return "init";
        if (ordering == CallOrdering.Upgrade) return "upgrade";
        if (ordering == CallOrdering.Bind) return "bind";
        if (ordering == CallOrdering.Grant) return "grant";
        if (ordering == CallOrdering.Revoke) return "revoke";
        return "transfer";
    }

    function expectedStateJson(Vm vm, DeclaredState memory state) internal returns (string memory) {
        string memory root = "declared-state";
        string[] memory resources = new string[](state.resources.length);
        for (uint256 i = 0; i < state.resources.length; i++) {
            string memory key = string.concat(root, ".resources.", vm.toString(i));
            string memory resourceJson = serializeStringValue(vm, key, "label", state.resources[i].label);
            resourceJson = vm.serializeString(key, "kind", state.resources[i].kind.name());
            resourceJson = state.resources[i].kind.emitJson(key, state.resources[i].data);
            resources[i] = resourceJson;
        }
        string memory json = vm.serializeUint(root, "chainId", state.chainId);
        json = vm.serializeString(root, "resources", resources);
        return json;
    }

    /// `serializeString` embeds a value that parses as JSON as that JSON; a
    /// prefix stops the parse and is then stripped from the serialized text.
    function serializeStringValue(Vm vm, string memory objectKey, string memory valueKey, string memory value)
        internal
        returns (string memory)
    {
        string memory field = string.concat("\"", valueKey, "\":\"");
        string memory json = vm.serializeString(objectKey, valueKey, string.concat("_", value));
        return vm.serializeJson(objectKey, vm.replace(json, string.concat(field, "_"), field));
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
