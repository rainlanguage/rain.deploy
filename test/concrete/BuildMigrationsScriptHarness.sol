// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {BuildMigrationsScript} from "../../src/abstract/BuildMigrationsScript.sol";
import {ScriptDeclaration} from "../../src/interface/IMigrationScript.sol";
import {SupportedNetwork} from "../../src/lib/LibRainDeploy.sol";

address constant FIXTURE_LINE_WRITER = address(0xB0B);
bytes32 constant FIXTURE_LINE_NAMESPACE = keccak256("fixture-namespace");

function fixtureLineNetworks() pure returns (SupportedNetwork[] memory) {
    SupportedNetwork[] memory networks = new SupportedNetwork[](2);
    networks[0] = SupportedNetwork({name: "one", chainId: 1, explorerUrl: "", defaultRpcUrl: "", graphNetwork: ""});
    networks[1] = SupportedNetwork({name: "two", chainId: 2, explorerUrl: "", defaultRpcUrl: "", graphNetwork: ""});
    return networks;
}

/// @dev A two-network line, exposing `BuildMigrationsScript`'s internal helpers.
contract BuildMigrationsScriptHarness is BuildMigrationsScript {
    function writer() internal pure override returns (address) {
        return FIXTURE_LINE_WRITER;
    }

    function namespace() internal pure override returns (bytes32) {
        return FIXTURE_LINE_NAMESPACE;
    }

    function lineNetworks() internal pure override returns (SupportedNetwork[] memory) {
        return fixtureLineNetworks();
    }

    function callLineNetworks() external pure returns (SupportedNetwork[] memory) {
        return lineNetworks();
    }

    function callBefore(string memory left, string memory right) external pure returns (bool) {
        return before(left, right);
    }

    function callSorted(string[] memory names) external pure returns (string[] memory) {
        return sorted(names);
    }

    function callRenderFor(string memory dir, SupportedNetwork[] memory networks) external returns (string memory) {
        return renderFor(dir, networks);
    }

    function callDeclaring(string memory path, string memory name, uint256 chainId)
        external
        returns (ScriptDeclaration memory)
    {
        return declaring(path, name, chainId);
    }
}
