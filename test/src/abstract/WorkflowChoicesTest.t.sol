// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm, VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {WorkflowChoicesTest} from "../../../src/abstract/WorkflowChoicesTest.sol";
import {SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";

contract WorkflowChoicesFixtureTest is WorkflowChoicesTest {
    function runScriptWorkflow() internal pure override returns (string memory) {
        return "test/fixture-workflow/run-script.yaml";
    }

    function scriptDir() internal pure override returns (string memory) {
        return "test/fixture-workflow/script";
    }

    function lineNetworks() internal pure override returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory networks = new SupportedNetwork[](1);
        networks[0] =
            SupportedNetwork({name: "ethereum", chainId: 1, explorerUrl: "", defaultRpcUrl: "", graphNetwork: ""});
        return networks;
    }

    function externalChoicesIn(string memory text, string memory input) external pure returns (string[] memory) {
        return choicesIn("fixture", text, input);
    }

    function externalAssertScripts(string[] memory scripts) external view {
        assertScripts("fixture", scripts);
    }

    function externalAssertNetworks(string[] memory networks) external pure {
        assertNetworks("fixture", networks);
    }

    function externalAssertOffered(string[] memory names, string[] memory run) external pure {
        assertOffered(names, run);
    }

    function externalScriptNames(Vm.DirEntry[] memory entries) external pure returns (string[] memory) {
        return scriptNames(entries);
    }

    function one(string memory value) internal pure returns (string[] memory) {
        string[] memory list = new string[](1);
        list[0] = value;
        return list;
    }

    /// The parser reads an input's list, skips comments, unquotes, and stops at the next key.
    function testChoicesReadTheInputsList() external view {
        string[] memory found = this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        type: choice\n        options:\n"
            "          # a comment\n          - 'base'\n\n          - bsc\n      sig:\n        options:\n          - run()\n",
            "network"
        );
        assertEq(found.length, 2, "two networks");
        assertEq(found[0], "base", "unquoted");
        assertEq(found[1], "bsc", "after a blank line");
    }

    /// Double quotes and a trailing comment are stripped from a choice.
    function testChoicesStripDoubleQuotesAndComments() external view {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  script:\n    options:\n      - \"20990101-example\"\n"
            "      - 20990102-other # the roles\n  network:\n",
            "script"
        );
        assertEq(found.length, 2, "two choices");
        assertEq(found[0], "20990101-example", "double quotes");
        assertEq(found[1], "20990102-other", "comment");
    }

    /// A line inside the options block that is not a choice is refused rather than ending the list.
    function testChoicesRefuseAStrayLine() external {
        vm.expectRevert(bytes("fixture input script has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  script:\n    options:\n      - a\n        continued\n      - b\n", "script");
    }

    /// An input without options, or without its key, is refused.
    function testChoicesRefuseAMissingList() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n", "script");
        vm.expectRevert(bytes("fixture input script has no options"));
        this.externalChoicesIn("inputs:\n  script:\n    type: choice\n", "script");
        vm.expectRevert(bytes("options outside the input"));
        this.externalChoicesIn("inputs:\n  script:\n  network:\n    options:\n      - base\n", "script");
        vm.expectRevert(bytes("fixture input script lists nothing"));
        this.externalChoicesIn("inputs:\n  script:\n    options:\n  network: x\n", "script");
    }

    /// A choice with no script and a repeated choice are refused.
    function testScriptChoicesRefuseABadEntry() external {
        vm.expectRevert(bytes("fixture lists 29990101-no-such-script"));
        this.externalAssertScripts(one("29990101-no-such-script"));
        string[] memory repeated = new string[](2);
        repeated[0] = "20990101-example";
        repeated[1] = "20990101-example";
        vm.expectRevert(bytes("fixture repeats 20990101-example"));
        this.externalAssertScripts(repeated);
    }

    /// A missing or extra network is refused.
    function testNetworkChoicesRefuseAnotherSet() external {
        vm.expectRevert(bytes("fixture misses ethereum"));
        this.externalAssertNetworks(one("base"));
        string[] memory two = new string[](2);
        two[0] = "ethereum";
        two[1] = "base";
        vm.expectRevert(bytes("fixture network count: 2 != 1"));
        this.externalAssertNetworks(two);
    }

    /// The script list refuses no scripts and a script nested under `script/`.
    function testScriptNamesRefuseNoScriptsAndNestedScripts() external {
        Vm.DirEntry[] memory entries = new Vm.DirEntry[](2);
        entries[0] =
            VmSafe.DirEntry({errorMessage: "", path: "script/Build.sol", depth: 1, isDir: false, isSymlink: false});
        entries[1] = VmSafe.DirEntry({
            errorMessage: "", path: "script/20990101-top.s.sol", depth: 1, isDir: false, isSymlink: false
        });
        string[] memory names = this.externalScriptNames(entries);
        assertEq(names.length, 1, "one script");
        assertEq(names[0], "20990101-top", "its name");
        Vm.DirEntry[] memory none = new Vm.DirEntry[](1);
        none[0] = entries[0];
        vm.expectRevert(bytes("no scripts"));
        this.externalScriptNames(none);
        entries[1] = VmSafe.DirEntry({
            errorMessage: "", path: "script/x/20990101-nested.s.sol", depth: 2, isDir: false, isSymlink: false
        });
        vm.expectRevert(bytes("nested script script/x/20990101-nested.s.sol"));
        this.externalScriptNames(entries);
    }

    /// The list ends at a key level with `options:`, and a trailing comment is stripped after any spaces.
    function testChoicesStopAtASiblingKeyAndStripSpacedComments() external view {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      - base  # two spaces\n      - 'bsc'  # quoted\n    default: base\n"
            "  sig: x\n",
            "network"
        );
        assertEq(found.length, 2, "two networks");
        assertEq(found[0], "base", "comment after two spaces");
        assertEq(found[1], "bsc", "quoted, comment after two spaces");
    }

    /// A line in the options block that does not start with a dash is refused.
    function testChoicesRefuseALineWithoutADash() external {
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      x bsc\n", "network");
    }

    /// Only an input directly under the first `inputs:` is read, not a key of the same name elsewhere.
    function testChoicesReadTheDispatchInput() external view {
        string[] memory found = this.externalChoicesIn(
            "jobs:\n  script:\n    options:\n      - wrong\non:\n  workflow_dispatch:\n    inputs:\n      script:\n"
            "        options:\n          - right\n",
            "script"
        );
        assertEq(found.length, 1, "one choice");
        assertEq(found[0], "right", "the dispatch input");
    }

    /// A workflow without `inputs:`, or whose inputs end before the input, is refused.
    function testChoicesRefuseAnInputOutsideInputs() external {
        vm.expectRevert(bytes("fixture has no inputs"));
        this.externalChoicesIn("jobs:\n  script:\n    options:\n      - a\n", "script");
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  inputs:\n    network:\n      options:\n        - base\njobs:\n  script:\n", "script"
        );
    }

    /// The input search skips blank lines and comments, and ends at the first key at or above the level of `inputs:`.
    function testChoicesSearchOnlyTheInputsBlock() external {
        string[] memory found = this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n\n# a comment\n      script:\n        options:\n          - right\n",
            "script"
        );
        assertEq(found.length, 1, "one choice");
        assertEq(found[0], "right", "past a blank line and a comment");
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_call:\n    inputs:\n      network:\n        options:\n          - base\n"
            "    secrets:\n      script:\n        options:\n          - wrong\n",
            "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        options:\n          - base\n"
            "  workflow_call:\n    inputs:\n      script:\n        options:\n          - wrong\n",
            "script"
        );
    }

    /// A key of the input's name that ends the `inputs:` block, or follows an empty block, is not the input.
    function testChoicesRefuseTheKeyThatEndsTheBlock() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        options:\n          - base\n"
            "    script:\n      options:\n        - wrong\n",
            "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      - base\nscript:\n  options:\n    - wrong\n", "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\nscript:\n  options:\n    - wrong\n", "script");
    }

    /// A key of the input's name nested under another input is not the input.
    function testChoicesReadOnlyAChildOfInputs() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\n  network:\n    script:\n      options:\n        - x\n", "script");
    }

    /// The parser trims an item's value, keeps an unterminated quote, and refuses an item that is not `- <value>`.
    function testChoicesReadEdgeItems() external {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      -   base\n      - 'bsc\n      - \"eth\n  sig: x\n", "network"
        );
        assertEq(found.length, 3, "three items");
        assertEq(found[0], "base", "trimmed");
        assertEq(found[1], "'bsc", "unterminated single quote kept");
        assertEq(found[2], "\"eth", "unterminated double quote kept");
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      -xethereum\n", "network");
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      -\n      - bsc\n", "network");
    }

    /// A script `run-script` does not offer is refused.
    function testAScriptNoWorkflowOffersIsRefused() external {
        this.externalAssertOffered(one("20990101-example"), one("20990101-example"));
        vm.expectRevert(bytes("no workflow offers 20990102-other"));
        this.externalAssertOffered(one("20990102-other"), one("20990101-example"));
    }
}
