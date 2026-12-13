// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibExtrospectBytecode} from "rain-extrospection-0.1.33/src/lib/LibExtrospectBytecode.sol";
import {LibRainDeploy} from "../lib/LibRainDeploy.sol";

import {
    DeployDeclaration,
    NetworkDependency,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase
} from "./RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "../lib/LibRainDeployDeclaration.sol";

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
    function checkDependenciesAreNonZeroAndUnique(DeployDeclaration memory d) internal pure {
        DeploySuite[] memory suites = allSuites(d);
        for (uint256 i = 0; i < suites.length; i++) {
            NetworkDependency[] memory deps = suites[i].dependencies;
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

    /// Every sibling or external deployment a suite embeds MUST be a declared
    /// dependency. A declared dependency need not be embedded: one resolved at
    /// runtime, e.g. through a registry, must still be on chain first. A
    /// sibling's deployments are the addresses its mechanism records on each of
    /// its networks, none of which MAY be zero.
    function checkEmbeddedDeploymentsAreDependencies(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        ExternalDeployment[] memory externals = d.externalDeployments;
        address[][] memory siblings = siblingDeployments(d, suites);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256[] memory constants = LibExtrospectBytecode.scanConstantsReachableInBytecode(suites[i].creationCode);
            for (uint256 j = 0; j < siblings.length; j++) {
                for (uint256 k = 0; k < siblings[j].length; k++) {
                    // A per-network mechanism's data holds the suite's own addresses, which are not its dependencies.
                    if (!holds(siblings[i], siblings[j][k])) {
                        checkDeclaredIfEmbedded(d, suites[i], constants, siblings[j][k]);
                    }
                }
            }
            for (uint256 j = 0; j < externals.length; j++) {
                checkDeclaredIfEmbedded(d, suites[i], constants, externals[j].deployedAddress);
            }
        }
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

    /// A suite whose creation code embeds `deployment` MUST declare it on every network. One whose mechanism data
    /// embeds it MUST declare it on each recorded network whose deploy step data embeds it, or on every network
    /// when no step data does.
    /// @param suite The suite.
    /// @param constants The constants reachable in its creation code.
    /// @param deployment An address the suite MUST declare where it embeds it.
    function checkDeclaredIfEmbedded(
        DeployDeclaration memory d,
        DeploySuite memory suite,
        uint256[] memory constants,
        address deployment
    ) internal view {
        bool inCode = holdsConstant(constants, deployment);
        if (!inCode && !containsAddress(suite.mechanismData, deployment)) {
            return;
        }
        uint256[] memory chainIds = suiteChainIds(suite);
        (bool[] memory recorded,) = recordedAddresses(d, suite);
        bool[] memory required = new bool[](chainIds.length);
        bool inStepData = false;
        for (uint256 i = 0; i < chainIds.length; i++) {
            required[i] = recorded[i] && containsAddress(deployStepData(d, suite, chainIds[i]), deployment);
            inStepData = inStepData || required[i];
        }
        if (chainIds.length == 0) {
            revert UndeclaredDependency(suite.suite, deployment);
        }
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (
                (inCode || !inStepData || required[i]) && !declares(suite.dependencies, suite.networks[i], deployment)
            ) {
                revert UndeclaredDependency(suite.suite, deployment);
            }
        }
    }

    /// Every declared dependency MUST be a sibling or external deployment, with
    /// the runtime code that declaration records.
    function checkDependencyRuntimeCodeIsKnown(DeployDeclaration memory d) internal view {
        DeploySuite[] memory suites = allSuites(d);
        ExternalDeployment[] memory externals = d.externalDeployments;
        address[][] memory siblings = siblingDeployments(d, suites);
        for (uint256 i = 0; i < suites.length; i++) {
            NetworkDependency[] memory deps = suites[i].dependencies;
            for (uint256 j = 0; j < deps.length; j++) {
                address dependency = deps[j].dependency.deployedAddress;
                bytes32 declared = keccak256(deps[j].dependency.runtimeCode);
                (uint256[] memory suiteIndexes, uint256[] memory externalIndexes) =
                    LibRainDeployDeclaration.resolveDependency(siblings, externals, suites[i].suite, dependency);
                for (uint256 k = 0; k < suiteIndexes.length; k++) {
                    checkSiblingCodeHash(d, suites[i].suite, deps[j], declared, suites[suiteIndexes[k]]);
                }
                for (uint256 k = 0; k < externalIndexes.length; k++) {
                    checkCodeHash(suites[i].suite, dependency, declared, externals[externalIndexes[k]].codeHash);
                }
            }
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
            if (
                recorded[j] && addresses[j] == deployment && LibRainDeploy.requiredOn(dependency, sibling.networks[j])
            ) {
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

    /// @param constants The constants reachable in a suite's creation code.
    /// @param needle The address.
    /// @return Whether `needle` is one of `constants`.
    function holdsConstant(uint256[] memory constants, address needle) internal pure returns (bool) {
        uint256 value = uint256(uint160(needle));
        for (uint256 i = 0; i < constants.length; i++) {
            if (constants[i] == value) {
                return true;
            }
        }
        return false;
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

    /// Searches for the address with its leading zero bytes stripped, as solc
    /// pushes a constant address.
    /// @param haystack The bytes to search.
    /// @param needle The address.
    /// @return Whether `haystack` contains it. Never for the zero address.
    function containsAddress(bytes memory haystack, address needle) internal pure returns (bool) {
        uint256 value = uint256(uint160(needle));
        uint256 width = 0;
        for (uint256 remaining = value; remaining != 0; remaining >>= 8) {
            width++;
        }
        if (width == 0 || haystack.length < width) {
            return false;
        }
        uint256 shift = 256 - width * 8;
        bytes32 target = bytes32(value << shift);
        bytes32 mask = bytes32(~uint256(0) << shift);
        uint256 last = haystack.length - width;
        for (uint256 i = 0; i <= last; i++) {
            bytes32 window;
            assembly ("memory-safe") {
                window := mload(add(add(haystack, 0x20), i))
            }
            if (window & mask == target) {
                return true;
            }
        }
        return false;
    }
}
