// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";

/// @title SubgraphSourceVm
/// @notice Serves `DECLARED_STATE_SUBGRAPH` per instance, as `vm.setEnv` is shared by every concurrent test.
contract SubgraphSourceVm {
    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    string internal sSource;

    constructor(string memory source) {
        sSource = source;
    }

    function envOr(string calldata name, string calldata defaultValue) external view returns (string memory) {
        if (keccak256(bytes(name)) == keccak256("DECLARED_STATE_SUBGRAPH")) return sSource;
        return defaultValue;
    }

    function readFile(string calldata path) external view returns (string memory) {
        return VM.readFile(path);
    }

    function parseJsonUint(string calldata json, string calldata key) external pure returns (uint256) {
        return VM.parseJsonUint(json, key);
    }

    function parseJsonBool(string calldata json, string calldata key) external pure returns (bool) {
        return VM.parseJsonBool(json, key);
    }

    function parseJsonAddressArray(string calldata json, string calldata key) external pure returns (address[] memory) {
        return VM.parseJsonAddressArray(json, key);
    }

    function keyExistsJson(string calldata json, string calldata key) external view returns (bool) {
        return VM.keyExistsJson(json, key);
    }

    function parseJsonBytes32Array(string calldata json, string calldata key) external pure returns (bytes32[] memory) {
        return VM.parseJsonBytes32Array(json, key);
    }

    function load(address target, bytes32 slot) external view returns (bytes32) {
        return VM.load(target, slot);
    }
}
