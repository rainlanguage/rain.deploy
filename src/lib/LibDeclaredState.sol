// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibStringList, StringList} from "rain-string-0.3.12/src/lib/list/LibStringList.sol";

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    ExpectedCall,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SubgraphSetQuery
} from "../interface/IResourceKind.sol";
import {PreStateCheck} from "../interface/IPreStateChecker.sol";

/// A contract the subgraph named `subgraph` indexes from `startBlock`, its creation block or earlier; unnamed, the
/// deploy repo's own deployment of rain.deploy's subgraph code.
struct DataSource {
    address target;
    uint256 startBlock;
    string subgraph;
}

struct DeclaredState {
    uint256 chainId;
    address rootSafe;
    Resource[] resources;
    DataSource[] dataSources;
}

/// `checks` hold before `calls` run and `expectations` after them.
struct DeclaredStatePlan {
    PlannedCall[] calls;
    PreStateCheck[] checks;
    PreStateCheck[] expectations;
    string[] expectationDescriptions;
}

library LibDeclaredState {
    error DeclaredStateWrongChain(uint256 declared, uint256 actual);
    error ResourceCheckFailed(string label, string reason);
    error ZeroRootSafe();
    error CallOrderCycle(string[] calls);
    error TimelockNotDeclared(address timelock, address target);
    error RootSafeNotDeclared(address rootSafe);
    error AbsenceNotIndexed(address target);
    error SubgraphBehind(uint256 indexedBlock, uint256 pinnedBlock);
    error DuplicateDataSource(address target);
    error DataSourceNotInSnapshot(address target);
    error DataSourceStartMismatch(address target, uint256 declaredStartBlock, uint256 snapshotStartBlock);
    error DataSourceStartsAfterCreation(address target, uint256 startBlock);
    error ExpectationUnmet(string label, address target, bytes data, bytes answer, bool success, bytes returnData);

    /// The index of the data source declared for `target` under `subgraph`, or `dataSources.length`.
    function dataSourceIndex(DataSource[] memory dataSources, address target, string memory subgraph)
        internal
        pure
        returns (uint256)
    {
        bytes32 name = keccak256(bytes(subgraph));
        for (uint256 i = 0; i < dataSources.length; i++) {
            if (dataSources[i].target == target && keccak256(bytes(dataSources[i].subgraph)) == name) return i;
        }
        return dataSources.length;
    }

    /// Whether a declared data source's deployment answers `query` on `target`: a named subgraph's always, and the
    /// deploy repo's own deployment of rain.deploy's code only for a query that follows data sources.
    function answeredByDataSource(DataSource[] memory dataSources, address target, SubgraphSetQuery memory query)
        internal
        pure
        returns (bool)
    {
        if (bytes(query.subgraph).length == 0 && !query.onDataSource) return false;
        return dataSourceIndex(dataSources, target, query.subgraph) < dataSources.length;
    }

    /// The JSON at `DECLARED_STATE_SUBGRAPH` holds the subgraph's `block`, `indexed`, the contracts rain.deploy's own
    /// deployment indexes from creation, `sets` keyed by checksummed target then the hash of the set's encoded query,
    /// each a list of bytes32 hints, and `dataSources` keyed by checksummed target, each the `startBlock` the
    /// snapshot was taken for and `indexedFromCreation`, whether the chain holds no code at the target before that
    /// block. `subgraphs` is keyed by subgraph name then checksummed target and holds the named data sources'
    /// entries, and `dataSources` the unnamed ones'.
    /// Fails with the refusal as return data rather than reverting, so only a kind that needs the set refuses.
    function subgraphSet(Vm vm, DataSource[] memory dataSources, Observation memory observation)
        internal
        view
        returns (bool, bytes memory)
    {
        SubgraphSetQuery memory query = abi.decode(observation.data, (SubgraphSetQuery));
        bytes32 key = keccak256(observation.data);
        bytes memory refusal = subgraphRefusal(vm, dataSources, observation.target, query);
        bool refused = refusal.length > 0;
        return (!refused, refused ? refusal : abi.encode(subgraphHints(vm, observation.target, key)));
    }

    /// Empty when the subgraph is present, at or past the pinned block, and indexes `target`.
    function subgraphRefusal(Vm vm, DataSource[] memory dataSources, address target, SubgraphSetQuery memory query)
        internal
        view
        returns (bytes memory)
    {
        string memory source = vm.envOr("DECLARED_STATE_SUBGRAPH", string(""));
        if (bytes(source).length == 0) {
            return abi.encodeWithSelector(AbsenceNotIndexed.selector, target);
        }
        string memory json = vm.readFile(source);
        uint256 indexedBlock = vm.parseJsonUint(json, ".block");
        if (indexedBlock < block.number) {
            return abi.encodeWithSelector(SubgraphBehind.selector, indexedBlock, block.number);
        }
        if (answeredByDataSource(dataSources, target, query)) {
            return dataSourceRefusal(vm, json, dataSources[dataSourceIndex(dataSources, target, query.subgraph)]);
        }
        if (bytes(query.subgraph).length > 0) {
            return abi.encodeWithSelector(AbsenceNotIndexed.selector, target);
        }
        address[] memory indexedTargets = vm.parseJsonAddressArray(json, ".indexed");
        for (uint256 i = 0; i < indexedTargets.length; i++) {
            if (indexedTargets[i] == target) return "";
        }
        return abi.encodeWithSelector(AbsenceNotIndexed.selector, target);
    }

    /// Empty when the snapshot was taken for `dataSource`'s declared start block and the chain held no code before it.
    function dataSourceRefusal(Vm vm, string memory json, DataSource memory dataSource)
        internal
        view
        returns (bytes memory)
    {
        string memory path = bytes(dataSource.subgraph).length == 0
            ? string.concat(".dataSources[\"", Strings.toChecksumHexString(dataSource.target), "\"]")
            : string.concat(
                ".subgraphs[\"", dataSource.subgraph, "\"][\"", Strings.toChecksumHexString(dataSource.target), "\"]"
            );
        if (!vm.keyExistsJson(json, path)) {
            return abi.encodeWithSelector(DataSourceNotInSnapshot.selector, dataSource.target);
        }
        uint256 snapshotStartBlock = vm.parseJsonUint(json, string.concat(path, ".startBlock"));
        if (snapshotStartBlock != dataSource.startBlock) {
            return abi.encodeWithSelector(
                DataSourceStartMismatch.selector, dataSource.target, dataSource.startBlock, snapshotStartBlock
            );
        }
        if (!vm.parseJsonBool(json, string.concat(path, ".indexedFromCreation"))) {
            return
                abi.encodeWithSelector(DataSourceStartsAfterCreation.selector, dataSource.target, dataSource.startBlock);
        }
        return "";
    }

    function subgraphHints(Vm vm, address target, bytes32 key) internal view returns (bytes32[] memory) {
        string memory json = vm.readFile(vm.envOr("DECLARED_STATE_SUBGRAPH", string("")));
        string memory path = string.concat(
            ".sets[\"", Strings.toChecksumHexString(target), "\"][\"", Strings.toHexString(uint256(key), 32), "\"]"
        );
        if (!vm.keyExistsJson(json, path)) return new bytes32[](0);
        return vm.parseJsonBytes32Array(json, path);
    }

    function observe(Vm vm, DataSource[] memory dataSources, Observation[] memory observations)
        internal
        view
        returns (ObservationResult[] memory)
    {
        ObservationResult[] memory results = new ObservationResult[](observations.length);
        for (uint256 i = 0; i < observations.length; i++) {
            Observation memory observation = observations[i];
            bool success;
            bytes memory returnData;
            if (observation.form == ObservationForm.StorageRead) {
                success = true;
                returnData = abi.encode(vm.load(observation.target, abi.decode(observation.data, (bytes32))));
            } else if (observation.form == ObservationForm.SubgraphSet) {
                (success, returnData) = subgraphSet(vm, dataSources, observation);
            } else if (observation.form == ObservationForm.Expectation) {
                ExpectedCall memory expected = abi.decode(observation.data, (ExpectedCall));
                // slither-disable-next-line calls-loop,low-level-calls
                (success, returnData) = observation.target.staticcall(expected.data);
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

    /// `batchSalt` is handed to every kind as the salt of the batch a bundle for this plan schedules.
    function plan(Vm vm, DeclaredState memory state, bytes32 batchSalt)
        internal
        view
        returns (DeclaredStatePlan memory)
    {
        if (state.chainId != block.chainid) {
            revert DeclaredStateWrongChain(state.chainId, block.chainid);
        }
        requireDeclaredRootSafe(state);
        for (uint256 i = 0; i < state.dataSources.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                if (
                    state.dataSources[i].target == state.dataSources[j].target
                        && keccak256(bytes(state.dataSources[i].subgraph))
                            == keccak256(bytes(state.dataSources[j].subgraph))
                ) {
                    revert DuplicateDataSource(state.dataSources[i].target);
                }
            }
        }
        PlannedCall[][] memory perResource = new PlannedCall[][](state.resources.length);
        ObservationResult[][] memory observed = new ObservationResult[][](state.resources.length);
        uint256 total = 0;
        uint256 totalObserved = 0;
        for (uint256 i = 0; i < state.resources.length; i++) {
            check(state.resources[i]);
            Resource memory resource = state.resources[i];
            observed[i] = observe(vm, state.dataSources, resource.kind.observe(resource.data));
            perResource[i] = resource.kind
                .plan(
                    state.rootSafe, batchSalt, resource.label, resource.data, siblings(state.resources, i), observed[i]
                );
            total += perResource[i].length;
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form == ObservationForm.StaticCall) {
                    totalObserved++;
                }
            }
        }
        requireDeclaredTimelocks(state, perResource);
        if (total == 0) {
            requireExpectationsMet(state.resources, observed);
        }
        return DeclaredStatePlan({
            calls: orderByEdges(perResource, total),
            checks: toChecks(observed, totalObserved),
            expectations: toExpectations(observed),
            expectationDescriptions: toExpectationDescriptions(state.resources, observed)
        });
    }

    function requireExpectationsMet(Resource[] memory resources, ObservationResult[][] memory observed) internal pure {
        for (uint256 i = 0; i < observed.length; i++) {
            for (uint256 j = 0; j < observed[i].length; j++) {
                ObservationResult memory result = observed[i][j];
                if (result.form != ObservationForm.Expectation) {
                    continue;
                }
                ExpectedCall memory expected = abi.decode(result.data, (ExpectedCall));
                if (!result.success || keccak256(result.returnData) != keccak256(expected.answer)) {
                    revert ExpectationUnmet(
                        resources[i].label,
                        result.target,
                        expected.data,
                        expected.answer,
                        result.success,
                        result.returnData
                    );
                }
            }
        }
    }

    function expectationCount(ObservationResult[][] memory observed) internal pure returns (uint256) {
        uint256 count = 0;
        for (uint256 i = 0; i < observed.length; i++) {
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form == ObservationForm.Expectation) {
                    count++;
                }
            }
        }
        return count;
    }

    function toExpectations(ObservationResult[][] memory observed) internal pure returns (PreStateCheck[] memory) {
        PreStateCheck[] memory expectations = new PreStateCheck[](expectationCount(observed));
        uint256 cursor = 0;
        for (uint256 i = 0; i < observed.length; i++) {
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form != ObservationForm.Expectation) {
                    continue;
                }
                ExpectedCall memory expected = abi.decode(observed[i][j].data, (ExpectedCall));
                expectations[cursor++] = PreStateCheck({
                    target: observed[i][j].target,
                    data: expected.data,
                    expectedResultHash: keccak256(abi.encode(true, expected.answer))
                });
            }
        }
        return expectations;
    }

    function toExpectationDescriptions(Resource[] memory resources, ObservationResult[][] memory observed)
        internal
        view
        returns (string[] memory)
    {
        string[] memory descriptions = new string[](expectationCount(observed));
        uint256 cursor = 0;
        for (uint256 i = 0; i < observed.length; i++) {
            for (uint256 j = 0; j < observed[i].length; j++) {
                if (observed[i][j].form != ObservationForm.Expectation) {
                    continue;
                }
                // slither-disable-next-line calls-loop
                descriptions[cursor++] = resources[i].kind.describe(resources[i].label, resources[i].data);
            }
        }
        return descriptions;
    }

    /// The root Safe's checks run only where a resource declares it.
    function requireDeclaredRootSafe(DeclaredState memory state) internal pure {
        if (state.rootSafe == address(0)) {
            revert ZeroRootSafe();
        }
        for (uint256 i = 0; i < state.resources.length; i++) {
            // slither-disable-next-line calls-loop
            if (state.resources[i].kind.declares(state.resources[i].data).safe == state.rootSafe) return;
        }
        revert RootSafeNotDeclared(state.rootSafe);
    }

    /// A timelock's checks run only where a resource declares it.
    function requireDeclaredTimelocks(DeclaredState memory state, PlannedCall[][] memory perResource) internal pure {
        for (uint256 i = 0; i < perResource.length; i++) {
            for (uint256 j = 0; j < perResource[i].length; j++) {
                address timelock = perResource[i][j].timelock;
                if (timelock != address(0) && !declaresTimelock(state, timelock)) {
                    revert TimelockNotDeclared(timelock, perResource[i][j].target);
                }
            }
        }
    }

    function declaresTimelock(DeclaredState memory state, address timelock) internal pure returns (bool) {
        for (uint256 i = 0; i < state.resources.length; i++) {
            // slither-disable-next-line calls-loop
            if (state.resources[i].kind.declares(state.resources[i].data).timelock == timelock) return true;
        }
        return false;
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
                if (observed[i][j].form != ObservationForm.StaticCall) {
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

    function orderByEdges(PlannedCall[][] memory perResource, uint256 total)
        internal
        pure
        returns (PlannedCall[] memory)
    {
        PlannedCall[] memory declared = new PlannedCall[](total);
        uint256 cursor = 0;
        for (uint256 i = 0; i < perResource.length; i++) {
            for (uint256 j = 0; j < perResource[i].length; j++) {
                declared[cursor++] = perResource[i][j];
            }
        }
        PlannedCall[] memory calls = new PlannedCall[](total);
        bool[] memory placed = new bool[](total);
        for (uint256 slot = 0; slot < total; slot++) {
            uint256 next = total;
            for (uint256 i = 0; i < total && next == total; i++) {
                if (!placed[i] && !waits(declared, placed, i)) next = i;
            }
            if (next == total) revert CallOrderCycle(unplacedDescriptions(declared, placed, total - slot));
            placed[next] = true;
            calls[slot] = declared[next];
        }
        return calls;
    }

    /// Whether an unplaced call must run before call `i`.
    function waits(PlannedCall[] memory calls, bool[] memory placed, uint256 i) internal pure returns (bool) {
        for (uint256 j = 0; j < calls.length; j++) {
            if (j == i || placed[j]) continue;
            if (shares(calls[j].creates, calls[i].uses) || shares(calls[j].uses, calls[i].destroys)) return true;
        }
        return false;
    }

    function shares(bytes32[] memory a, bytes32[] memory b) internal pure returns (bool) {
        for (uint256 i = 0; i < a.length; i++) {
            for (uint256 j = 0; j < b.length; j++) {
                if (a[i] == b[j]) return true;
            }
        }
        return false;
    }

    function unplacedDescriptions(PlannedCall[] memory calls, bool[] memory placed, uint256 count)
        internal
        pure
        returns (string[] memory)
    {
        string[] memory descriptions = new string[](count);
        uint256 cursor = 0;
        for (uint256 i = 0; i < calls.length; i++) {
            if (!placed[i]) descriptions[cursor++] = calls[i].description;
        }
        return descriptions;
    }

    /// The data of every resource other than `index` that has its kind.
    function siblings(Resource[] memory resources, uint256 index) internal pure returns (bytes[] memory) {
        bytes[] memory found = new bytes[](resources.length);
        uint256 count = 0;
        for (uint256 i = 0; i < resources.length; i++) {
            if (i != index && resources[i].kind == resources[index].kind) found[count++] = resources[i].data;
        }
        assembly ("memory-safe") {
            mstore(found, count)
        }
        return found;
    }

    function check(Resource memory resource) internal view {
        string memory reason = resource.kind.check(resource.data);
        if (bytes(reason).length != 0) {
            revert ResourceCheckFailed(resource.label, reason);
        }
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

    /// Every subgraph set the state's resources read: the `subgraph-snapshot` tool's input.
    function subgraphObservationsJson(DeclaredState memory state) internal view returns (string memory) {
        StringList entries = StringList.wrap(0);
        bool first = true;
        for (uint256 i = 0; i < state.resources.length; i++) {
            Resource memory resource = state.resources[i];
            Observation[] memory observations = resource.kind.observe(resource.data);
            for (uint256 j = 0; j < observations.length; j++) {
                if (observations[j].form != ObservationForm.SubgraphSet) continue;
                entries = LibStringList.append(
                    entries,
                    string.concat(first ? "" : ",", subgraphObservationJson(state.dataSources, observations[j]))
                );
                first = false;
            }
        }
        return string.concat("[", LibStringList.join(entries), "]");
    }

    function subgraphObservationJson(DataSource[] memory dataSources, Observation memory observation)
        internal
        pure
        returns (string memory)
    {
        SubgraphSetQuery memory query = abi.decode(observation.data, (SubgraphSetQuery));
        string memory json = string.concat(
            "{\"target\":\"",
            Strings.toChecksumHexString(observation.target),
            "\",\"key\":\"",
            Strings.toHexString(uint256(keccak256(observation.data)), 32),
            "\",\"subgraph\":\"",
            Strings.escapeJSON(query.subgraph),
            "\",\"declared\":",
            answeredByDataSource(dataSources, observation.target, query) ? "true" : "false"
        );
        return string.concat(
            json,
            ",\"collection\":\"",
            Strings.escapeJSON(query.collection),
            "\",\"filter\":\"",
            Strings.escapeJSON(query.filter),
            "\",\"fields\":",
            fieldsJson(query.fields),
            "}"
        );
    }

    function fieldsJson(string[] memory fields) internal pure returns (string memory) {
        string memory json = "[";
        for (uint256 i = 0; i < fields.length; i++) {
            json = string.concat(json, i == 0 ? "\"" : ",\"", Strings.escapeJSON(fields[i]), "\"");
        }
        return string.concat(json, "]");
    }

    /// The declared data sources: the `subgraph-snapshot` tool's second input.
    function subgraphDataSourcesJson(DeclaredState memory state) internal pure returns (string memory) {
        StringList entries = StringList.wrap(0);
        for (uint256 i = 0; i < state.dataSources.length; i++) {
            entries = LibStringList.append(
                entries,
                string.concat(
                    i == 0 ? "{\"target\":\"" : ",{\"target\":\"",
                    Strings.toChecksumHexString(state.dataSources[i].target),
                    "\",\"startBlock\":",
                    Strings.toString(state.dataSources[i].startBlock),
                    ",\"subgraph\":\"",
                    Strings.escapeJSON(state.dataSources[i].subgraph),
                    "\"}"
                )
            );
        }
        return string.concat("[", LibStringList.join(entries), "]");
    }

    function expectedStateHash(DeclaredState memory state) internal pure returns (bytes32) {
        return keccak256(bytes(expectedStateJson(state)));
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
                    ". ",
                    calls[i].timelock == address(0)
                        ? ""
                        : string.concat("[timelock ", Strings.toChecksumHexString(calls[i].timelock), "] "),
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
