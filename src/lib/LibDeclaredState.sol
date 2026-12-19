// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibStringList, StringList} from "rain-string-0.3.12/src/lib/list/LibStringList.sol";

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    CallOrdering,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../interface/IResourceKind.sol";
import {PreStateCheck} from "../interface/IPreStateChecker.sol";

struct DeclaredState {
    uint256 chainId;
    address rootSafe;
    Resource[] resources;
}

struct DeclaredStatePlan {
    PlannedCall[] calls;
    PreStateCheck[] checks;
}

library LibDeclaredState {
    error DeclaredStateWrongChain(uint256 declared, uint256 actual);
    error ResourceCheckFailed(string label, string reason);
    error ZeroRootSafe();

    function observe(Vm vm, Observation[] memory observations) internal view returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](observations.length);
        for (uint256 i = 0; i < observations.length; i++) {
            Observation memory observation = observations[i];
            bool success;
            bytes memory returnData;
            if (observation.form == ObservationForm.StorageRead) {
                success = true;
                returnData = abi.encode(vm.load(observation.target, abi.decode(observation.data, (bytes32))));
            } else {
                // slither-disable-next-line calls-loop,low-level-calls
                (success, returnData) = observation.target.staticcall(observation.data);
            }
            results[i] = ObservationResult({
                form: observation.form,
                target: observation.target,
                data: observation.data,
                success: success,
                returnData: returnData
            });
        }
        return results;
    }

    function plan(Vm vm, DeclaredState memory state) internal view returns (DeclaredStatePlan memory) {
        if (state.chainId != block.chainid) {
            revert DeclaredStateWrongChain(state.chainId, block.chainid);
        }
        if (state.rootSafe == address(0)) {
            revert ZeroRootSafe();
        }
        PlannedCall[][] memory perResource = new PlannedCall[][](state.resources.length);
        ObservationResult[][] memory observed = new ObservationResult[][](state.resources.length);
        uint256 total = 0;
        uint256 totalObserved = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            check(state.resources[i]);
            Resource memory resource = state.resources[i];
            observed[i] = observe(vm, resource.kind.observe(resource.data));
            perResource[i] = resource.kind.plan(state.rootSafe, resource.label, resource.data, observed[i]);
            total += perResource[i].length;
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form == ObservationForm.StaticCall) {
                    totalObserved++;
                }
            }
        }
        return DeclaredStatePlan({calls: orderCalls(perResource, total), checks: toChecks(observed, totalObserved)});
    }

    function toChecks(ObservationResult[][] memory observed, uint256 total)
        internal
        pure
        returns (PreStateCheck[] memory)
    {
        PreStateCheck[] memory checks = new PreStateCheck[](total);
        uint256 cursor = 0;
        for (uint256 i = 0; i < observed.length; i++) {
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form == ObservationForm.StorageRead) {
                    continue;
                }
                checks[cursor++] = PreStateCheck({
                    target: observed[i][j].target,
                    data: observed[i][j].data,
                    expectedResultHash: keccak256(abi.encode(observed[i][j].success, observed[i][j].returnData))
                });
            }
        }
        return checks;
    }

    function orderCalls(PlannedCall[][] memory perResource, uint256 total)
        internal
        pure
        returns (PlannedCall[] memory)
    {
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
        StringList resources = StringList.wrap(0);
        for (uint256 i = 0; i < state.resources.length; i++) {
            resources = LibStringList.append(
                resources,
                string.concat(
                    i == 0 ? "{\"label\":\"" : ",{\"label\":\"",
                    Strings.escapeJSON(state.resources[i].label),
                    "\",\"kind\":\"",
                    Strings.escapeJSON(state.resources[i].kind.name()),
                    "\",",
                    state.resources[i].kind.emitJson(state.resources[i].data),
                    "}"
                )
            );
        }
        return string.concat(
            "{\"chainId\":",
            Strings.toString(state.chainId),
            ",\"rootSafe\":\"",
            Strings.toChecksumHexString(state.rootSafe),
            "\",\"resources\":[",
            LibStringList.join(resources),
            "]}"
        );
    }

    function describePlan(PlannedCall[] memory calls) internal pure returns (string memory) {
        if (calls.length == 0) {
            return "no changes";
        }
        StringList out = StringList.wrap(0);
        for (uint256 i = 0; i < calls.length; i++) {
            out = LibStringList.append(
                out,
                string.concat(
                    Strings.toString(i + 1),
                    ". [",
                    orderingName(calls[i].ordering),
                    calls[i].timelock == address(0)
                        ? ""
                        : string.concat(", timelock ", Strings.toChecksumHexString(calls[i].timelock)),
                    "] ",
                    calls[i].description,
                    " (",
                    Strings.toChecksumHexString(calls[i].target),
                    ")\n"
                )
            );
        }
        return LibStringList.join(out);
    }
}
