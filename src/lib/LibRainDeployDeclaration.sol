// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Arrays} from "@openzeppelin-contracts-5.7.0/utils/Arrays.sol";

import {
    DependencyCycle,
    DependencyRuntimeCodeMismatch,
    DeployDeclaration,
    DeployMechanismHandler,
    DeploySuite,
    DuplicateDeploySuite,
    DuplicateMechanism,
    ExternalDeployment,
    InvalidDeploySuiteKey,
    MechanismUnclaimed,
    UnknownDependency,
    UnrecordedOnNetwork
} from "../abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "./LibRainDeploy.sol";
import {LibDeploySuiteCopy} from "./LibDeploySuiteCopy.sol";
import {LibRainDeployMemory} from "./LibRainDeployMemory.sol";

/// @dev The at sign between a suite key's name and its tag.
uint256 constant SUITE_TAG_SEPARATOR = uint8(bytes1("@"));

/// @dev Bit `c` set for each byte `c` a suite key's name may hold, `a-z` and `-`: one shift tests a byte.
uint256 constant SUITE_NAME_ALPHABET =
    ((uint256(1) << (uint256(uint8(bytes1("z"))) + 1)) - (uint256(1) << uint8(bytes1("a"))))
        | (uint256(1) << uint8(bytes1("-")));

/// @dev The name alphabet plus `0-9` and `_`, the bytes a suite key's tag may hold.
uint256 constant SUITE_TAG_ALPHABET = SUITE_NAME_ALPHABET
    | ((uint256(1) << (uint256(uint8(bytes1("9"))) + 1)) - (uint256(1) << uint8(bytes1("0"))))
    | (uint256(1) << uint8(bytes1("_")));

/// A declaration's suites, snapshots by reference, with each suite's `recordedOnly` in the same order, those addresses
/// as `recordedByAddress` sorts them, once `built`.
struct DeploySuiteIndex {
    bool built;
    DeploySuite[] suites;
    address[][] recorded;
    uint256[] byAddress;
}

/// What a local deploy simulating `network` threads through every suite and dependency it places.
struct LocalDeployContext {
    DeployDeclaration d;
    DeploySuiteIndex index;
    Vm vm;
    string network;
}

/// @title LibRainDeployDeclaration
/// @notice The core layer of a declaration, and what every layer composes with.
library LibRainDeployDeclaration {
    /// The workflow `extend` declares the dispatch choices in.
    string constant DISPATCH_WORKFLOW = ".github/workflows/manual-sol-artifacts.yaml";

    /// Sets `d.networks` and `d.deployNetworks` to every one of Rain's networks and `d.dispatchWorkflow` to
    /// `DISPATCH_WORKFLOW`.
    /// @param d The declaration, mutated.
    function extend(DeployDeclaration memory d) internal pure {
        setNetworks(d, LibRainDeploy.supportedNetworks());
        d.dispatchWorkflow = DISPATCH_WORKFLOW;
    }

    /// Sets `d.networks` and `d.deployNetworks` each to its own copy of `networks`.
    /// @param d The declaration, mutated.
    /// @param networks The networks.
    function setNetworks(DeployDeclaration memory d, string[] memory networks) internal pure {
        d.networks = copy(networks);
        d.deployNetworks = copy(networks);
    }

    /// Sets `d.deployNetworks` to a copy of `networks`, leaving `d.networks`.
    /// @param d The declaration, mutated.
    /// @param networks The networks a run deploys to.
    function setDeployNetworks(DeployDeclaration memory d, string[] memory networks) internal pure {
        d.deployNetworks = copy(networks);
    }

    /// @param d The declaration.
    /// @return A copy of `d.networks`.
    function everyNetwork(DeployDeclaration memory d) internal pure returns (string[] memory) {
        return copy(d.networks);
    }

    function copy(string[] memory networks) private pure returns (string[] memory) {
        string[] memory copied = new string[](networks.length);
        for (uint256 i = 0; i < copied.length; i++) {
            copied[i] = networks[i];
        }
        return copied;
    }

    /// Appends `suites` to `d.released`, giving each naming no networks a copy of `d.networks`, then its mechanism's
    /// `addRecordedNetworks`. Each suite's mechanism, with its config, MUST already be in `d`.
    /// @param d The declaration, mutated.
    /// @param suites The released suites, copied before that fill.
    function addReleased(DeployDeclaration memory d, DeploySuite[] memory suites) internal view {
        DeploySuite[] memory released = new DeploySuite[](d.released.length + suites.length);
        for (uint256 i = 0; i < d.released.length; i++) {
            released[i] = d.released[i];
        }
        for (uint256 i = 0; i < suites.length; i++) {
            DeploySuite memory suite = LibDeploySuiteCopy.copy(suites[i]);
            fillNetworks(suite, d);
            d.mechanisms[mechanismIndexOf(d, suite)].addRecordedNetworks(d, suite);
            released[d.released.length + i] = suite;
        }
        d.released = released;
    }

    function fillNetworks(DeploySuite memory suite, DeployDeclaration memory d) private pure {
        if (suite.networks.length == 0) {
            suite.networks = everyNetwork(d);
        }
    }

    /// The index in `d.mechanisms` of the one whose id is `id`, refusing `DuplicateMechanism` for a list repeating
    /// an id and `MechanismUnclaimed` for none.
    /// @param d The declaration.
    /// @param id The mechanism id.
    /// @param subject The suite key or record file `MechanismUnclaimed` names.
    /// @return Its index.
    function mechanismIndexById(DeployDeclaration memory d, bytes32 id, string memory subject)
        internal
        pure
        returns (uint256)
    {
        DeployMechanismHandler[] memory handlers = d.mechanisms;
        uint256 found = handlers.length;
        for (uint256 i = 0; i < handlers.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                if (handlers[j].id == handlers[i].id) {
                    revert DuplicateMechanism(handlers[i].id);
                }
            }
            if (handlers[i].id == id) {
                found = i;
            }
        }
        if (found == handlers.length) {
            revert MechanismUnclaimed(subject);
        }
        return found;
    }

    /// @param d The declaration.
    /// @param id The mechanism id.
    /// @param subject The suite key or record file `MechanismUnclaimed` names.
    /// @return Its handler, by reference.
    function mechanismById(DeployDeclaration memory d, bytes32 id, string memory subject)
        internal
        pure
        returns (DeployMechanismHandler memory)
    {
        return d.mechanisms[mechanismIndexById(d, id, subject)];
    }

    /// @param h The handler.
    /// @return A copy of `h`, `config` included.
    function copyHandler(DeployMechanismHandler memory h) internal pure returns (DeployMechanismHandler memory) {
        return DeployMechanismHandler(
            h.id,
            bytes.concat(h.config),
            h.deployedAddress,
            h.recordedAddress,
            h.deployStepData,
            h.references,
            h.deployStep,
            h.deployStepLocally,
            h.deployLocally,
            h.deployLocallyOnChain,
            h.addRecordedNetworks,
            h.checkNetworkFrozen,
            h.checkOnChain,
            h.checkBroadcastSeat,
            h.checkDeclaration,
            h.checkNetwork,
            h.logVerification,
            h.writeSuiteSnapshot,
            h.releasedMechanismData,
            h.releasedImport,
            h.legacyRecordId,
            h.checkNetworks
        );
    }

    /// Appends a copy of `handler` to `d.mechanisms`, refusing `DuplicateMechanism` for an id already there.
    /// @param d The declaration, mutated.
    /// @param handler The mechanism.
    function addMechanism(DeployDeclaration memory d, DeployMechanismHandler memory handler) internal pure {
        DeployMechanismHandler[] memory mechanisms = new DeployMechanismHandler[](d.mechanisms.length + 1);
        for (uint256 i = 0; i < d.mechanisms.length; i++) {
            if (d.mechanisms[i].id == handler.id) {
                revert DuplicateMechanism(handler.id);
            }
            mechanisms[i] = d.mechanisms[i];
        }
        mechanisms[d.mechanisms.length] = copyHandler(handler);
        d.mechanisms = mechanisms;
    }

    /// The name half of a suite key.
    /// @param suite The suite key.
    /// @return The name half.
    function suiteKeyName(string memory suite) internal pure returns (string memory) {
        bytes memory key = bytes(suite);
        uint256 length = key.length;
        for (uint256 i = 0; i < key.length; i++) {
            if (key[i] == "@") {
                length = i;
                break;
            }
        }
        bytes memory name = new bytes(length);
        for (uint256 i = 0; i < length; i++) {
            name[i] = key[i];
        }
        return string(name);
    }

    /// The mechanism id a suite's `mechanismData` declares: its first word. Refuses `MechanismUnclaimed` for data
    /// shorter than a word.
    /// @param suite The suite.
    /// @return The id.
    function mechanismIdOf(DeploySuite memory suite) internal view returns (bytes32) {
        (bool full, bytes32 id) = suite.mechanismData.firstWord();
        if (!full) {
            revert MechanismUnclaimed(suite.suite);
        }
        return id;
    }

    /// @param d The declaration.
    /// @param suite The suite.
    /// @return The index in `d.mechanisms` of the mechanism its data declares.
    function mechanismIndexOf(DeployDeclaration memory d, DeploySuite memory suite) internal view returns (uint256) {
        return mechanismIndexById(d, mechanismIdOf(suite), suite.suite);
    }

    /// @param d The declaration.
    /// @param suite The suite.
    /// @return The handler of the mechanism its data declares.
    function mechanismOf(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (DeployMechanismHandler memory)
    {
        return d.mechanisms[mechanismIndexOf(d, suite)];
    }

    /// Refuses `InvalidDeploySuiteKey` for a key outside the registry's alphabet.
    function checkSuiteKey(uint256 index, string memory suite) internal pure {
        bytes memory key = bytes(suite);
        uint256 length = key.length;
        uint256 alphabet = SUITE_NAME_ALPHABET;
        // Where the tag starts, and zero until an `@` is seen. Zero is not a
        // position a tag can start at, because an `@` opening the key leaves
        // the name half empty and is refused below.
        uint256 tagStart = 0;

        for (uint256 i = 0; i < length; i++) {
            uint256 char;
            assembly ("memory-safe") {
                char := byte(0, mload(add(add(key, 0x20), i)))
            }
            if (char == SUITE_TAG_SEPARATOR) {
                if (i == 0 || tagStart != 0) {
                    revert InvalidDeploySuiteKey(index, suite);
                }
                tagStart = i + 1;
                alphabet = SUITE_TAG_ALPHABET;
            } else if ((alphabet >> char) & 1 == 0) {
                revert InvalidDeploySuiteKey(index, suite);
            }
        }

        // The empty key and a trailing at sign: the loop only refuses bytes that are there.
        if (tagStart == length) {
            revert InvalidDeploySuiteKey(index, suite);
        }
    }

    /// The released suites, refusing an invalid or repeated key.
    function allSuites(DeployDeclaration memory d) internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = releasedSuites(d);

        uint256[] memory keys = new uint256[](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            checkSuiteKey(i, suites[i].suite);
            keys[i] = uint256(keccak256(bytes(suites[i].suite)));
        }
        // Sorted, a repeated key sits beside itself.
        keys = Arrays.sort(keys);
        for (uint256 i = 1; i < keys.length; i++) {
            if (keys[i] == keys[i - 1]) {
                for (uint256 j = 0; j < suites.length; j++) {
                    if (uint256(keccak256(bytes(suites[j].suite))) == keys[i]) {
                        revert DuplicateDeploySuite(suites[j].suite);
                    }
                }
            }
        }

        return suites;
    }

    /// The released suites in a fresh array, uncopied and unchecked.
    function releasedSuites(DeployDeclaration memory d) private pure returns (DeploySuite[] memory) {
        DeploySuite[] memory released = d.released;
        DeploySuite[] memory suites = new DeploySuite[](released.length);
        for (uint256 i = 0; i < released.length; i++) {
            suites[i] = released[i];
        }
        return suites;
    }

    /// @param suite The suite.
    /// @return Whether its mechanism records an address for it on each of its `networks`, in order.
    /// @return That address where it does, in the same order.
    function recordedAddresses(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (bool[] memory, address[] memory)
    {
        uint256[] memory chainIds = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(suite.networks));
        DeployMechanismHandler memory mechanism = d.mechanisms[mechanismIndexOf(d, suite)];
        bool[] memory recorded = new bool[](chainIds.length);
        address[] memory addresses = new address[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            (recorded[i], addresses[i]) = mechanism.recordedAddress(d, suite, chainIds[i]);
        }
        return (recorded, addresses);
    }

    /// @param recorded Whether each of `addresses` is recorded.
    /// @param addresses The addresses, compacted in place.
    /// @return The recorded entries of `addresses`, in order.
    function onlyRecorded(bool[] memory recorded, address[] memory addresses) internal pure returns (address[] memory) {
        uint256 count = 0;
        for (uint256 i = 0; i < addresses.length; i++) {
            if (recorded[i]) {
                addresses[count++] = addresses[i];
            }
        }
        assembly ("memory-safe") {
            mstore(addresses, count)
        }
        return addresses;
    }

    /// @param suite The suite.
    /// @return The address its mechanism records for it on each of its `networks` it records one on, in order.
    function recordedOnly(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (address[] memory)
    {
        (bool[] memory recorded, address[] memory addresses) = recordedAddresses(d, suite);
        return onlyRecorded(recorded, addresses);
    }

    /// @param suite The suite.
    /// @param chainId The chain.
    /// @return The address its mechanism records for it on `chainId`, refusing `UnrecordedOnNetwork` where it records
    /// none.
    function recordedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (address)
    {
        uint256 mechanism = mechanismIndexOf(d, suite);
        (bool recorded, address recordedAt) = d.mechanisms[mechanism].recordedAddress(d, suite, chainId);
        if (!recorded) {
            revert UnrecordedOnNetwork(suite.suite, chainId);
        }
        return recordedAt;
    }

    /// @param data The data.
    /// @return Each 32-byte word of `data`, a trailing partial word zero-padded on the right.
    function words(bytes memory data) internal pure returns (uint256[] memory) {
        uint256[] memory values = new uint256[]((data.length + 31) / 32);
        for (uint256 i = 0; i < values.length; i++) {
            uint256 value;
            assembly ("memory-safe") {
                value := mload(add(add(data, 0x20), mul(i, 0x20)))
            }
            values[i] = value;
        }
        uint256 tail = data.length % 32;
        if (tail != 0) {
            values[values.length - 1] &= type(uint256).max << (256 - tail * 8);
        }
        return values;
    }

    /// @return `a` followed by `b`, in a new array.
    function concatValues(uint256[] memory a, uint256[] memory b) internal pure returns (uint256[] memory) {
        uint256[] memory values = new uint256[](a.length + b.length);
        for (uint256 i = 0; i < a.length; i++) {
            values[i] = a[i];
        }
        for (uint256 i = 0; i < b.length; i++) {
            values[a.length + i] = b[i];
        }
        return values;
    }

    /// @param addresses The addresses.
    /// @param needle The address.
    /// @return Whether `addresses` holds `needle`.
    function holds(address[] memory addresses, address needle) internal pure returns (bool) {
        for (uint256 i = 0; i < addresses.length; i++) {
            if (addresses[i] == needle) {
                return true;
            }
        }
        return false;
    }

    /// The indexes of every suite recording `dependency` on one of its networks and of every external deployment at
    /// it, refusing `UnknownDependency` naming `declaring` where there is neither.
    /// @param byAddress Each suite's `recordedOnly`, as `recordedByAddress` sorts them.
    function resolveDependency(
        uint256[] memory byAddress,
        ExternalDeployment[] memory externals,
        string memory declaring,
        address dependency
    ) internal pure returns (uint256[] memory, uint256[] memory) {
        uint256 first = Arrays.lowerBoundMemory(byAddress, uint256(uint160(dependency)) << 96);
        uint256 end = first;
        while (end < byAddress.length && byAddress[end] >> 96 == uint256(uint160(dependency))) {
            end++;
        }
        uint256[] memory suiteIndexes = new uint256[](end - first);
        uint256 suiteCount = 0;
        for (uint256 i = first; i < end; i++) {
            // A suite recording `dependency` on several networks appears once per network, adjacent.
            if (i == first || byAddress[i] != byAddress[i - 1]) {
                suiteIndexes[suiteCount++] = uint256(uint96(byAddress[i]));
            }
        }
        uint256[] memory externalIndexes = new uint256[](externals.length);
        uint256 externalCount = 0;
        for (uint256 i = 0; i < externals.length; i++) {
            if (externals[i].deployedAddress == dependency) {
                externalIndexes[externalCount++] = i;
            }
        }
        if (suiteCount + externalCount == 0) {
            revert UnknownDependency(declaring, dependency);
        }
        assembly ("memory-safe") {
            mstore(suiteIndexes, suiteCount)
            mstore(externalIndexes, externalCount)
        }
        return (suiteIndexes, externalIndexes);
    }

    /// @param recorded Each suite's `recordedOnly`.
    /// @return Each address in `recorded` above the index of the suite recording it, ascending, so every suite
    /// recording an address sits in one run in suite order.
    function recordedByAddress(address[][] memory recorded) internal pure returns (uint256[] memory) {
        uint256 count = 0;
        for (uint256 i = 0; i < recorded.length; i++) {
            count += recorded[i].length;
        }
        uint256[] memory keys = new uint256[](count);
        count = 0;
        for (uint256 i = 0; i < recorded.length; i++) {
            for (uint256 j = 0; j < recorded[i].length; j++) {
                keys[count++] = (uint256(uint160(recorded[i][j])) << 96) | i;
            }
        }
        return Arrays.sort(keys);
    }

    /// An unbuilt index, built from `d` by the first closure over it that needs one.
    function emptyIndex() internal pure returns (DeploySuiteIndex memory) {
        return DeploySuiteIndex({
            built: false, suites: new DeploySuite[](0), recorded: new address[][](0), byAddress: new uint256[](0)
        });
    }

    /// Builds `index` from `d` unless it is already built.
    function buildIndex(DeployDeclaration memory d, DeploySuiteIndex memory index) internal view {
        if (index.built) {
            return;
        }
        // Uncopied: per-suite checks close over every suite, so copying here allocates O(suites^2).
        DeploySuite[] memory suites = releasedSuites(d);
        address[][] memory recorded = new address[][](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            recorded[i] = recordedOnly(d, suites[i]);
        }
        index.suites = suites;
        index.recorded = recorded;
        index.byAddress = recordedByAddress(recorded);
        index.built = true;
    }

    /// `suite`'s dependencies on `ctx.network` then every suite dependency's own there, transitively and first entry
    /// winning per address, refusing `DependencyCycle` where they reach one of `own`.
    /// @param ctx `ctx.index` MUST be `emptyIndex()` or built from `ctx.d` as it is now.
    /// @param own Every address `suite` occupies on the networks it is deployed to.
    function dependencyClosure(LocalDeployContext memory ctx, DeploySuite memory suite, address[] memory own)
        internal
        view
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory closure;
        string[] memory declarers;
        uint256 count;
        string memory network = ctx.network;
        {
            NetworkDependency[] memory deps = suite.dependencies.get();
            if (deps.length == 0) {
                return new DeployDependency[](0);
            }
            buildIndex(ctx.d, ctx.index);
            // Past the first level every entry is a distinct recorded sibling or external address.
            uint256 bound = deps.length + ctx.index.byAddress.length + ctx.d.externalDeployments.length;
            closure = new DeployDependency[](bound);
            // Allocated before any reclaim window so `appendNew` writes never dangle.
            for (uint256 k = 0; k < bound; k++) {
                closure[k] = DeployDependency(address(0), bytes32(0));
            }
            declarers = new string[](bound);
            count = appendNew(closure, declarers, 0, deps, network, suite.suite);
        }
        for (uint256 i = 0; i < count; i++) {
            if (holds(own, closure[i].deployedAddress)) {
                revert DependencyCycle(suite.suite);
            }
            (uint256[] memory suiteIndexes,) = resolveDependency(
                ctx.index.byAddress, ctx.d.externalDeployments, declarers[i], closure[i].deployedAddress
            );
            for (uint256 j = 0; j < suiteIndexes.length; j++) {
                DeploySuite memory reached = ctx.index.suites[suiteIndexes[j]];
                uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
                count = appendNew(closure, declarers, count, reached.dependencies.get(), network, reached.suite);
                LibRainDeployMemory.reclaim(pointer);
            }
        }
        assembly ("memory-safe") {
            mstore(closure, count)
            mstore(declarers, count)
        }
        return closure;
    }

    function appendNew(
        DeployDependency[] memory closure,
        string[] memory declarers,
        uint256 count,
        NetworkDependency[] memory deps,
        string memory network,
        string memory declarer
    ) private pure returns (uint256) {
        for (uint256 i = 0; i < deps.length; i++) {
            if (!LibRainDeploy.requiredOn(deps[i], network)) {
                continue;
            }
            uint256 j = 0;
            while (j < count && closure[j].deployedAddress != deps[i].dependency.deployedAddress) {
                j++;
            }
            if (j == count) {
                closure[count].deployedAddress = deps[i].dependency.deployedAddress;
                closure[count].codeHash = deps[i].dependency.codeHash;
                declarers[count] = declarer;
                count++;
            }
        }
        return count;
    }

    /// Places each dependency in `suite`'s dependency closure at its address: one of `ctx.d`'s suites by that suite's
    /// own local deploy, so it carries its constructed state; anything else by etching its runtime code. Refuses
    /// `DependencyRuntimeCodeMismatch` unless the code placed is its declared runtime code.
    /// @param ctx `ctx.index` MUST be `emptyIndex()` or built from `ctx.d` as it is now.
    /// @param own Every address `suite` occupies on `ctx.network`.
    function etchDependencyClosure(LocalDeployContext memory ctx, DeploySuite memory suite, address[] memory own)
        internal
    {
        DeployDependency[] memory closure = dependencyClosure(ctx, suite, own);
        for (uint256 i = 0; i < closure.length; i++) {
            DeployDependency memory dependency = closure[i];
            // Already placed: a second local deploy would collide with what its constructor created.
            if (dependency.deployedAddress.codehash == dependency.codeHash) {
                continue;
            }
            (uint256[] memory suiteIndexes, uint256[] memory externalIndexes) = resolveDependency(
                ctx.index.byAddress, ctx.d.externalDeployments, suite.suite, dependency.deployedAddress
            );
            if (suiteIndexes.length == 0) {
                bytes memory runtimeCode = ctx.d.externalDeployments[externalIndexes[0]].runtimeCode.get();
                bytes32 runtimeCodeHash = keccak256(runtimeCode);
                if (runtimeCodeHash != dependency.codeHash) {
                    revert DependencyRuntimeCodeMismatch(
                        suite.suite, dependency.deployedAddress, dependency.codeHash, runtimeCodeHash
                    );
                }
                ctx.vm.etch(dependency.deployedAddress, runtimeCode);
                continue;
            }
            DeploySuite memory placing = ctx.index.suites[suiteIndexes[0]];
            ctx.d.mechanisms[mechanismIndexOf(ctx.d, placing)].deployLocally(ctx, placing);
            bytes32 expectedCodeHash = dependency.codeHash;
            bytes32 actualCodeHash = keccak256(dependency.deployedAddress.code);
            if (actualCodeHash != expectedCodeHash) {
                revert DependencyRuntimeCodeMismatch(
                    placing.suite, dependency.deployedAddress, expectedCodeHash, actualCodeHash
                );
            }
        }
    }

    /// @param suites The suites to search.
    /// @param requested The key to select.
    /// @return The index in `suites` of the suite `requested` selects, `suites.length` if none.
    function suiteIndex(DeploySuite[] memory suites, string memory requested) internal pure returns (uint256) {
        bytes32 requestedHash = keccak256(bytes(requested));
        for (uint256 i = 0; i < suites.length; i++) {
            if (keccak256(bytes(suites[i].suite)) == requestedHash) {
                return i;
            }
        }
        return suites.length;
    }
}
