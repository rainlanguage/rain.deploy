// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {SupportedNetwork} from "../lib/LibRainDeploy.sol";

/// @title WorkflowChoicesTest
/// @notice The dispatch choices of `runScriptWorkflow()` name existing scripts
/// and exactly `lineNetworks()`, and every script is offered.
abstract contract WorkflowChoicesTest is Test {
    function runScriptWorkflow() internal pure virtual returns (string memory) {
        return ".github/workflows/run-script.yaml";
    }

    function scriptDir() internal pure virtual returns (string memory) {
        return "script";
    }

    function lineNetworks() internal pure virtual returns (SupportedNetwork[] memory);

    function indentation(string memory line) internal pure returns (uint256) {
        bytes memory raw = bytes(line);
        uint256 i = 0;
        while (i < raw.length && raw[i] == " ") {
            i++;
        }
        return i;
    }

    function isInert(string memory line) internal pure returns (bool) {
        bytes memory trimmed = bytes(vm.trim(line));
        return trimmed.length == 0 || trimmed[0] == "#";
    }

    /// `value` without a trailing ` # ...` comment and without one pair of enclosing single or double quotes.
    function unquote(string memory value) internal pure returns (string memory) {
        string[] memory commented = vm.split(value, " #");
        bytes memory raw = bytes(vm.trim(commented[0]));
        bool single = raw.length >= 2 && raw[0] == "'" && raw[raw.length - 1] == "'";
        bool double = raw.length >= 2 && raw[0] == '"' && raw[raw.length - 1] == '"';
        if (single || double) {
            bytes memory inner = new bytes(raw.length - 2);
            for (uint256 i = 0; i < inner.length; i++) {
                inner[i] = raw[i + 1];
            }
            return string(inner);
        }
        return string(raw);
    }

    /// The `options` of `input` in `workflow`.
    function choices(string memory workflow, string memory input) internal view returns (string[] memory) {
        return choicesIn(workflow, vm.readFile(workflow), input);
    }

    /// The index of the line of `input` directly under the first `inputs:` of `lines`, read from `workflow`.
    function inputLine(string memory workflow, string[] memory lines, string memory input)
        internal
        pure
        returns (uint256)
    {
        uint256 i = 0;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("inputs:")) {
            i++;
        }
        assertTrue(i < lines.length, string.concat(workflow, " has no inputs"));
        uint256 inputsIndentation = indentation(lines[i]);
        i++;
        bytes32 header = keccak256(bytes(string.concat(input, ":")));
        uint256 childIndentation = 0;
        bool matched = false;
        for (; i < lines.length; i++) {
            if (isInert(lines[i])) {
                continue;
            }
            if (indentation(lines[i]) <= inputsIndentation) {
                break;
            }
            if (childIndentation == 0) {
                childIndentation = indentation(lines[i]);
            }
            if (indentation(lines[i]) == childIndentation && keccak256(bytes(vm.trim(lines[i]))) == header) {
                matched = true;
                break;
            }
        }
        assertTrue(matched, string.concat(workflow, " has no input ", input));
        return i;
    }

    /// The `options` of `input` in the workflow text `text`, read from `workflow`.
    function choicesIn(string memory workflow, string memory text, string memory input)
        internal
        pure
        returns (string[] memory)
    {
        string[] memory lines = vm.split(text, "\n");
        uint256 i = inputLine(workflow, lines, input);
        uint256 inputIndentation = indentation(lines[i]);
        i++;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("options:")) {
            assertTrue(isInert(lines[i]) || indentation(lines[i]) > inputIndentation, "options outside the input");
            i++;
        }
        assertTrue(i < lines.length, string.concat(workflow, " input ", input, " has no options"));
        uint256 optionsIndentation = indentation(lines[i]);
        i++;
        string[] memory found = new string[](lines.length - i);
        uint256 count = 0;
        for (; i < lines.length; i++) {
            if (isInert(lines[i])) {
                continue;
            }
            if (indentation(lines[i]) <= optionsIndentation) {
                break;
            }
            bytes memory item = bytes(vm.trim(lines[i]));
            assertTrue(
                item.length >= 2 && item[0] == "-" && item[1] == " ",
                string.concat(workflow, " input ", input, " has a line that is not a choice")
            );
            bytes memory choice = new bytes(item.length - 2);
            for (uint256 j = 0; j < choice.length; j++) {
                choice[j] = item[j + 2];
            }
            found[count] = unquote(vm.trim(string(choice)));
            count++;
        }
        assertTrue(count > 0, string.concat(workflow, " input ", input, " lists nothing"));
        assembly ("memory-safe") {
            mstore(found, count)
        }
        return found;
    }

    function contains(string[] memory list, string memory value) internal pure returns (bool) {
        for (uint256 i = 0; i < list.length; i++) {
            if (keccak256(bytes(list[i])) == keccak256(bytes(value))) {
                return true;
            }
        }
        return false;
    }

    /// Each of `scripts` is a script under `scriptDir()`, once.
    function assertScripts(string memory workflow, string[] memory scripts) internal view {
        for (uint256 i = 0; i < scripts.length; i++) {
            assertTrue(
                vm.exists(string.concat(scriptDir(), "/", scripts[i], ".s.sol")),
                string.concat(workflow, " lists ", scripts[i])
            );
            for (uint256 j = i + 1; j < scripts.length; j++) {
                assertTrue(
                    keccak256(bytes(scripts[i])) != keccak256(bytes(scripts[j])),
                    string.concat(workflow, " repeats ", scripts[i])
                );
            }
        }
    }

    /// `networks` are exactly `lineNetworks()`.
    function assertNetworks(string memory workflow, string[] memory networks) internal pure {
        SupportedNetwork[] memory lines = lineNetworks();
        assertEq(networks.length, lines.length, string.concat(workflow, " network count"));
        for (uint256 i = 0; i < lines.length; i++) {
            assertTrue(contains(networks, lines[i].name), string.concat(workflow, " misses ", lines[i].name));
        }
    }

    /// Each `runScriptWorkflow()` script choice is a script under `scriptDir()`, once.
    function testRunScriptChoicesAreScripts() external view {
        assertScripts(runScriptWorkflow(), choices(runScriptWorkflow(), "script"));
    }

    /// `runScriptWorkflow()` offers exactly `lineNetworks()`.
    function testNetworkChoicesAreTheLineNetworks() external view {
        assertNetworks(runScriptWorkflow(), choices(runScriptWorkflow(), "network"));
    }

    /// Every script under `scriptDir()` is offered by `runScriptWorkflow()`.
    function testEveryScriptIsDispatchable() external view {
        assertOffered(scriptNames(vm.readDir(scriptDir(), 2)), choices(runScriptWorkflow(), "script"));
    }

    /// The names of the `.s.sol` scripts among `entries`, each directly under the read directory.
    function scriptNames(Vm.DirEntry[] memory entries) internal pure returns (string[] memory) {
        string[] memory names = new string[](entries.length);
        uint256 count = 0;
        for (uint256 i = 0; i < entries.length; i++) {
            string memory path = entries[i].path;
            if (!vm.contains(path, ".s.sol")) {
                continue;
            }
            assertTrue(entries[i].depth == 1, string.concat("nested script ", path));
            string[] memory parts = vm.split(path, "/");
            names[count] = vm.replace(parts[parts.length - 1], ".s.sol", "");
            count++;
        }
        assertTrue(count > 0, "no scripts");
        assembly ("memory-safe") {
            mstore(names, count)
        }
        return names;
    }

    /// Each of `names` is in `run`.
    function assertOffered(string[] memory names, string[] memory run) internal pure {
        for (uint256 i = 0; i < names.length; i++) {
            assertTrue(contains(run, names[i]), string.concat("no workflow offers ", names[i]));
        }
    }
}
