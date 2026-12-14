// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Arrays} from "@openzeppelin-contracts-5.7.0/utils/Arrays.sol";
import {LibRainDeploy} from "../lib/LibRainDeploy.sol";

import {
    DeployDeclaration,
    DeployMechanismHandler,
    NetworkDependency,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase
} from "./RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "../lib/LibRainDeployDeclaration.sol";
import {LibRainDeployMemory} from "../lib/LibRainDeployMemory.sol";

/// The dispatch workflow has no `suite` input with an `options` list.
/// @param workflow The workflow path.
error DispatchChoicesUnreadable(string workflow);

/// @param choice A dispatch choice that names no declared suite.
error DispatchChoiceNotDeclared(string choice);

/// @param choice A dispatch choice listed more than once.
error DispatchChoiceRepeated(string choice);

/// @param suite A declared suite the dispatch workflow does not offer.
error SuiteNotDispatchable(string suite);

/// @param suite The suite declaring the zero address as a dependency.
error ZeroDependency(string suite);

/// @param suite The suite.
/// @param dependency The dependency it declares more than once.
error RepeatedDependency(string suite, address dependency);

/// @param suite The sibling.
/// @param chainId The chain its mechanism records the zero address on.
error ZeroRecordedAddress(string suite, uint256 chainId);

/// @param suite The suite.
/// @param reached A sibling or external deployment its code embeds but it does not declare.
error UndeclaredDependency(string suite, address reached);

/// @param deployment The external deployment.
/// @param codeHash The hash it declares.
/// @param runtimeCodeHash The hash of the runtime code it carries.
error ExternalRuntimeCodeMismatch(address deployment, bytes32 codeHash, bytes32 runtimeCodeHash);

/// @param suite The suite.
/// @param dependency The dependency.
/// @param declaredCodeHash The hash of the runtime code the suite declares at it.
/// @param expectedCodeHash The hash its sibling or external declaration records.
error DependencyRuntimeCodeMismatch(
    string suite, address dependency, bytes32 declaredCodeHash, bytes32 expectedCodeHash
);

/// @title RainDeployDeclarationChecks
/// @notice Offline checks of the declaration fields only a dispatch, a verifier
/// or a broadcast reads: suite keys against the dispatch workflow
/// and dependency lists against the addresses
/// each suite's code embeds.
abstract contract RainDeployDeclarationChecks is RainDeploySuitesBase, Test {
    /// @param line A line of YAML.
    /// @return Its count of leading spaces.
    function indentation(string memory line) internal pure returns (uint256) {
        bytes memory raw = bytes(line);
        uint256 i = 0;
        while (i < raw.length && raw[i] == " ") {
            i++;
        }
        return i;
    }

    /// @param line A line of YAML.
    /// @return Whether it is blank or a comment.
    function isInert(string memory line) internal pure returns (bool) {
        bytes memory trimmed = bytes(vm.trim(line));
        return trimmed.length == 0 || trimmed[0] == "#";
    }

    /// @return The `options` of the dispatch workflow's `suite` input.
    function dispatchChoices(DeployDeclaration memory d) internal view returns (string[] memory) {
        string memory workflow = d.dispatchWorkflow;
        string[] memory lines = vm.split(vm.readFile(workflow), "\n");
        uint256 i = 0;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("suite:")) {
            i++;
        }
        if (i == lines.length) {
            revert DispatchChoicesUnreadable(workflow);
        }
        uint256 inputIndentation = indentation(lines[i]);
        i++;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("options:")) {
            if (!isInert(lines[i]) && indentation(lines[i]) <= inputIndentation) {
                revert DispatchChoicesUnreadable(workflow);
            }
            i++;
        }
        if (i == lines.length) {
            revert DispatchChoicesUnreadable(workflow);
        }
        i++;
        string[] memory choices = new string[](lines.length - i);
        uint256 count = 0;
        for (; i < lines.length; i++) {
            if (isInert(lines[i])) {
                continue;
            }
            bytes memory item = bytes(vm.trim(lines[i]));
            if (item.length < 2 || item[0] != "-" || item[1] != " ") {
                break;
            }
            bytes memory choice = new bytes(item.length - 2);
            for (uint256 j = 0; j < choice.length; j++) {
                choice[j] = item[j + 2];
            }
            choices[count] = vm.trim(string(choice));
            count++;
        }
        if (count == 0) {
            revert DispatchChoicesUnreadable(workflow);
        }
        assembly ("memory-safe") {
            mstore(choices, count)
        }
        return choices;
    }

    /// The dispatch choices MUST be exactly the declared suite keys, each once.
    function checkDispatchChoicesAreTheSuiteKeys(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        string[] memory choices = dispatchChoices(d);
        for (uint256 i = 0; i < choices.length; i++) {
            if (suiteIndex(suites, choices[i]) == suites.length) {
                revert DispatchChoiceNotDeclared(choices[i]);
            }
            for (uint256 j = i + 1; j < choices.length; j++) {
                if (keccak256(bytes(choices[i])) == keccak256(bytes(choices[j]))) {
                    revert DispatchChoiceRepeated(choices[i]);
                }
            }
        }
        for (uint256 i = 0; i < suites.length; i++) {
            bool offered = false;
            for (uint256 j = 0; j < choices.length; j++) {
                offered = offered || keccak256(bytes(suites[i].suite)) == keccak256(bytes(choices[j]));
            }
            if (!offered) {
                revert SuiteNotDispatchable(suites[i].suite);
            }
        }
    }

    /// No suite MAY declare the zero address as a dependency, or one address twice on any one network.
    function checkDependenciesAreNonZeroAndUnique(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            NetworkDependency[] memory deps = suites[i].dependencies.get();
            for (uint256 j = 0; j < deps.length; j++) {
                if (deps[j].dependency.deployedAddress == address(0)) {
                    revert ZeroDependency(suites[i].suite);
                }
                for (uint256 k = j + 1; k < deps.length; k++) {
                    if (
                        deps[j].dependency.deployedAddress == deps[k].dependency.deployedAddress
                            && networksOverlap(deps[j], deps[k])
                    ) {
                        revert RepeatedDependency(suites[i].suite, deps[j].dependency.deployedAddress);
                    }
                }
            }
            LibRainDeployMemory.reclaim(pointer);
        }
    }

    /// Whether any network is in both `a.networks` and `b.networks`.
    function networksOverlap(NetworkDependency memory a, NetworkDependency memory b) internal pure returns (bool) {
        for (uint256 i = 0; i < a.networks.length; i++) {
            if (LibRainDeploy.requiredOn(b, a.networks[i])) {
                return true;
            }
        }
        return false;
    }

    /// Every sibling or external deployment a suite's mechanism references on a network it records MUST be a
    /// dependency declared on that network. A declared dependency need not be referenced: one resolved at runtime,
    /// e.g. through a registry, must still be on chain first. A sibling's deployments are the addresses its mechanism
    /// records on each of its networks, none of which MAY be zero.
    function checkEmbeddedDeploymentsAreDependencies(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        ExternalDeployment[] memory externals = d.externalDeployments;
        for (uint256 i = 0; i < externals.length; i++) {
            bytes32 runtimeCodeHash = externals[i].runtimeCode.hash();
            if (runtimeCodeHash != externals[i].codeHash) {
                revert ExternalRuntimeCodeMismatch(externals[i].deployedAddress, externals[i].codeHash, runtimeCodeHash);
            }
        }
        address[][] memory siblings = siblingDeployments(d, suites);
        uint256[] memory deployments = sortedDeployments(siblings, externals);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            checkSuiteReferencesDeclared(d, suites[i], deployments, siblings[i], externals);
            LibRainDeployMemory.reclaim(pointer);
        }
    }

    /// @param suite The suite.
    /// @param deployments Every sibling and external deployment, ascending.
    /// @param own The suite's own recorded deployments.
    /// @param externals The external deployments.
    function checkSuiteReferencesDeclared(
        DeployDeclaration memory d,
        DeploySuite memory suite,
        uint256[] memory deployments,
        address[] memory own,
        ExternalDeployment[] memory externals
    ) internal view {
        uint256[] memory chainIds = suiteChainIds(suite);
        (bool[] memory recorded,) = recordedAddresses(d, suite);
        uint256[] memory networkIndexes = recordedIndexes(recorded);
        uint256[] memory recordedChainIds = new uint256[](networkIndexes.length);
        for (uint256 n = 0; n < networkIndexes.length; n++) {
            recordedChainIds[n] = chainIds[networkIndexes[n]];
        }
        uint256[][] memory references = d.mechanisms[mechanismIndexOf(d, suite)].references(d, suite, recordedChainIds);
        NetworkDependency[] memory deps = suite.dependencies.get();
        for (uint256 n = 0; n < networkIndexes.length; n++) {
            checkReferencesDeclared(
                suite, deps, suite.networks[networkIndexes[n]], references[n], deployments, own, externals
            );
        }
    }

    /// @param recorded Whether each network is recorded.
    /// @return The indexes of the recorded networks.
    function recordedIndexes(bool[] memory recorded) internal pure returns (uint256[] memory) {
        uint256 count = 0;
        for (uint256 n = 0; n < recorded.length; n++) {
            if (recorded[n]) {
                count++;
            }
        }
        uint256[] memory indexes = new uint256[](count);
        count = 0;
        for (uint256 n = 0; n < recorded.length; n++) {
            if (recorded[n]) {
                indexes[count++] = n;
            }
        }
        return indexes;
    }

    /// @param siblings Each suite's recorded deployments.
    /// @param externals The external deployments.
    /// @return Every sibling and external deployment, ascending.
    function sortedDeployments(address[][] memory siblings, ExternalDeployment[] memory externals)
        internal
        pure
        returns (uint256[] memory)
    {
        uint256 count = externals.length;
        for (uint256 i = 0; i < siblings.length; i++) {
            count += siblings[i].length;
        }
        uint256[] memory deployments = new uint256[](count);
        count = 0;
        for (uint256 i = 0; i < siblings.length; i++) {
            for (uint256 k = 0; k < siblings[i].length; k++) {
                deployments[count++] = uint256(uint160(siblings[i][k]));
            }
        }
        for (uint256 j = 0; j < externals.length; j++) {
            deployments[count++] = uint256(uint160(externals[j].deployedAddress));
        }
        return Arrays.sort(deployments);
    }

    /// @param suite The suite.
    /// @param deps The suite's dependencies.
    /// @param network The network its mechanism references `references` on.
    /// @param references The values its mechanism references there.
    /// @param deployments Every sibling and external deployment, ascending.
    /// @param own The suite's own recorded deployments.
    /// @param externals The external deployments.
    function checkReferencesDeclared(
        DeploySuite memory suite,
        NetworkDependency[] memory deps,
        string memory network,
        uint256[] memory references,
        uint256[] memory deployments,
        address[] memory own,
        ExternalDeployment[] memory externals
    ) internal pure {
        if (deployments.length == 0) {
            return;
        }
        uint256 lowest = deployments[0];
        uint256 highest = deployments[deployments.length - 1];
        for (uint256 r = 0; r < references.length; r++) {
            if (references[r] < lowest || references[r] > highest) {
                continue;
            }
            uint256 at = Arrays.lowerBoundMemory(deployments, references[r]);
            if (at == deployments.length || deployments[at] != references[r]) {
                continue;
            }
            // A reference below `deployments`' bound fits an address.
            // forge-lint: disable-next-line(unsafe-typecast)
            address deployment = address(uint160(references[r]));
            // A per-network mechanism's references hold the suite's own addresses, which are not its dependencies.
            if (holds(own, deployment) && !isExternal(externals, deployment)) {
                continue;
            }
            if (!declares(deps, network, deployment)) {
                revert UndeclaredDependency(suite.suite, deployment);
            }
        }
    }

    /// @param externals The external deployments.
    /// @param needle The address.
    /// @return Whether `needle` is an external deployment.
    function isExternal(ExternalDeployment[] memory externals, address needle) internal pure returns (bool) {
        for (uint256 j = 0; j < externals.length; j++) {
            if (externals[j].deployedAddress == needle) {
                return true;
            }
        }
        return false;
    }

    /// @param suites Every suite of `d`.
    /// @return The address each suite's mechanism records on each of its networks it records one on.
    function siblingDeployments(DeployDeclaration memory d, DeploySuite[] memory suites)
        internal
        view
        returns (address[][] memory)
    {
        if (LibRainDeploy.declaredNetworkConfigs(d.networks).length == 0) {
            revert LibRainDeploy.NoNetworks();
        }
        address[][] memory deployments = new address[][](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256[] memory chainIds = suiteChainIds(suites[i]);
            (bool[] memory recorded, address[] memory addresses) = recordedAddresses(d, suites[i]);
            for (uint256 j = 0; j < chainIds.length; j++) {
                if (recorded[j] && addresses[j] == address(0)) {
                    revert ZeroRecordedAddress(suites[i].suite, chainIds[j]);
                }
            }
            deployments[i] = LibRainDeployDeclaration.onlyRecorded(recorded, addresses);
        }
        return deployments;
    }

    /// @param addresses The addresses.
    /// @param needle The address.
    /// @return Whether `addresses` holds `needle`.
    function holds(address[] memory addresses, address needle) internal pure returns (bool) {
        return LibRainDeployDeclaration.holds(addresses, needle);
    }

    /// Every declared dependency MUST be a sibling or external deployment, with
    /// the runtime code that declaration records.
    function checkDependencyRuntimeCodeIsKnown(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        address[][] memory siblings = siblingDeployments(d, suites);
        uint256[] memory byAddress = LibRainDeployDeclaration.recordedByAddress(siblings);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            NetworkDependency[] memory deps = suites[i].dependencies.get();
            for (uint256 j = 0; j < deps.length; j++) {
                checkDependencyCodeKnown(d, suites, suites[i].suite, deps[j], byAddress);
            }
            LibRainDeployMemory.reclaim(pointer);
        }
    }

    /// @param suites Every suite of `d`.
    /// @param suite The suite declaring `dependency`.
    /// @param byAddress `suites`' recorded deployments, as `recordedByAddress` sorts them.
    function checkDependencyCodeKnown(
        DeployDeclaration memory d,
        DeploySuite[] memory suites,
        string memory suite,
        NetworkDependency memory dependency,
        uint256[] memory byAddress
    ) internal view {
        address deployment = dependency.dependency.deployedAddress;
        bytes32 declared = dependency.dependency.codeHash;
        ExternalDeployment[] memory externals = d.externalDeployments;
        (uint256[] memory suiteIndexes, uint256[] memory externalIndexes) =
            LibRainDeployDeclaration.resolveDependency(byAddress, externals, suite, deployment);
        for (uint256 k = 0; k < suiteIndexes.length; k++) {
            checkSiblingCodeHash(d, suite, dependency, declared, suites[suiteIndexes[k]]);
        }
        for (uint256 k = 0; k < externalIndexes.length; k++) {
            checkCodeHash(suite, deployment, declared, externals[externalIndexes[k]].codeHash);
        }
    }

    /// `declared` MUST be `sibling`'s expected code hash on every network `dependency` is required on where `sibling`
    /// is recorded at its address.
    /// @param d The declaration.
    /// @param suite The suite declaring the dependency.
    /// @param dependency The dependency.
    /// @param declared The hash of the runtime code declared at it.
    /// @param sibling The suite recorded at it.
    function checkSiblingCodeHash(
        DeployDeclaration memory d,
        string memory suite,
        NetworkDependency memory dependency,
        bytes32 declared,
        DeploySuite memory sibling
    ) internal view {
        address deployment = dependency.dependency.deployedAddress;
        uint256[] memory chainIds = suiteChainIds(sibling);
        (bool[] memory recorded, address[] memory addresses) = recordedAddresses(d, sibling);
        for (uint256 j = 0; j < chainIds.length; j++) {
            if (recorded[j] && addresses[j] == deployment && LibRainDeploy.requiredOn(dependency, sibling.networks[j]))
            {
                checkCodeHash(suite, deployment, declared, checkedExpectedBytecodeHash(d, sibling, chainIds[j]));
            }
        }
    }

    /// @param suite The suite declaring the dependency.
    /// @param dependency The dependency.
    /// @param declared The hash of the runtime code declared at it.
    /// @param expected The hash recorded for it.
    function checkCodeHash(string memory suite, address dependency, bytes32 declared, bytes32 expected) internal pure {
        if (declared != expected) {
            revert DependencyRuntimeCodeMismatch(suite, dependency, declared, expected);
        }
    }

    /// @param deps A dependency list.
    /// @param network The `[rpc_endpoints]` alias.
    /// @param needle The address.
    /// @return Whether the list declares it.
    function declares(NetworkDependency[] memory deps, string memory network, address needle)
        internal
        pure
        returns (bool)
    {
        for (uint256 i = 0; i < deps.length; i++) {
            if (deps[i].dependency.deployedAddress == needle && LibRainDeploy.requiredOn(deps[i], network)) {
                return true;
            }
        }
        return false;
    }
}
