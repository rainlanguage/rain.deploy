// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {CallOrdering, Observation, PlannedCall, Resource} from "../interface/IResourceKind.sol";
import {PreStateCheck} from "../interface/IPreStateChecker.sol";

struct DeclaredState {
    uint256 chainId;
    Resource[] resources;
}

library LibDeclaredState {
    error DeclaredStateWrongChain(uint256 declared, uint256 actual);
    error ResourceCheckFailed(string label, string reason);
    error ObservationFailed(address target, bytes data, bytes result);

    function observe(Observation[] memory observations) internal view returns (bytes[] memory) {
        bytes[] memory results = new bytes[](observations.length);
        for (uint256 i = 0; i < observations.length; i++) {
            // slither-disable-next-line calls-loop
            (bool success, bytes memory result) = observations[i].target.staticcall(observations[i].data);
            if (!success) {
                revert ObservationFailed(observations[i].target, observations[i].data, result);
            }
            results[i] = result;
        }
        return results;
    }

    function preStateChecks(DeclaredState memory state) internal view returns (PreStateCheck[] memory) {
        Observation[][] memory perResource = new Observation[][](state.resources.length);
        uint256 total = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            perResource[i] = state.resources[i].kind.observe(state.resources[i].data);
            total += perResource[i].length;
        }
        PreStateCheck[] memory checks = new PreStateCheck[](total);
        uint256 cursor = 0;
        for (uint256 i = 0; i < perResource.length; i++) {
            bytes[] memory results = observe(perResource[i]);
            for (uint256 j = 0; j < results.length; j++) {
                checks[cursor++] = PreStateCheck({
                    target: perResource[i][j].target,
                    data: perResource[i][j].data,
                    expectedReturnHash: keccak256(results[j])
                });
            }
        }
        return checks;
    }

    function plan(DeclaredState memory state) internal view returns (PlannedCall[] memory) {
        if (state.chainId != block.chainid) {
            revert DeclaredStateWrongChain(state.chainId, block.chainid);
        }
        PlannedCall[][] memory perResource = new PlannedCall[][](state.resources.length);
        uint256 total = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            check(state.resources[i]);
            Resource memory resource = state.resources[i];
            perResource[i] =
                resource.kind.plan(resource.label, resource.data, observe(resource.kind.observe(resource.data)));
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

    function expectedStateJson(DeclaredState memory state) internal pure returns (string memory) {
        string memory resources = "";
        for (uint256 i = 0; i < state.resources.length; i++) {
            resources = string.concat(
                resources,
                i == 0 ? "{\"label\":\"" : ",{\"label\":\"",
                Strings.escapeJSON(state.resources[i].label),
                "\",\"kind\":\"",
                Strings.escapeJSON(state.resources[i].kind.name()),
                "\",",
                state.resources[i].kind.emitJson(state.resources[i].data),
                "}"
            );
        }
        return string.concat("{\"chainId\":", Strings.toString(state.chainId), ",\"resources\":[", resources, "]}");
    }

    function describePlan(PlannedCall[] memory calls) internal pure returns (string memory) {
        if (calls.length == 0) {
            return "no changes";
        }
        string memory out = "";
        for (uint256 i = 0; i < calls.length; i++) {
            out = string.concat(
                out,
                Strings.toString(i + 1),
                ". [",
                orderingName(calls[i].ordering),
                calls[i].timelocked ? ", timelocked" : "",
                "] ",
                calls[i].description,
                " (",
                Strings.toChecksumHexString(calls[i].target),
                ")\n"
            );
        }
        return out;
    }
}
