// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {MIGRATION_HEAD_GENESIS} from "../interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../interface/IMigrationScript.sol";
import {LibMigrationRegistryDeploy} from "../lib/LibMigrationRegistryDeploy.sol";
import {SupportedNetwork} from "../lib/LibRainDeploy.sol";
import {LibScriptDeclarations} from "../lib/LibScriptDeclarations.sol";
            string memory contractId = string.concat(name, ":", stem(artifact, 5));
            if (vm.parseJsonBytes(vm.readFile(artifacts[index].path), ".bytecode.object").length == 0) continue;
            address instance = vm.deployCode(contractId);
            try ISaltScript(instance).declaration(chainId) returns (ScriptDeclaration memory candidate) {
                if (found != address(0)) revert ManyDeclarations(path);
                found = instance;
                declared = candidate;
            } catch {}
        }
        if (found == address(0)) revert NoDeclaration(path);
        return declared;
    }

    /// @notice Every script in `dir` with its declaration on `chainId`, in
    /// path order; reverts on a script that does not declare itself, or on
    /// any rule `LibScriptDeclarations` holds one chain's declarations to.
    /// @param dir The directory.
    /// @param chainId The chain id.
    /// @return Each script's path.
    /// @return Each script's declaration on `chainId`.
    function discover(string memory dir, uint256 chainId) public returns (string[] memory, ScriptDeclaration[] memory) {
/// @title BuildMigrationsScript
/// @notice Reads every `script/*.s.sol`'s own declaration, reverts unless all
/// of them are valid together on every network of the line (`lineNetworks`),
/// and writes `migrations.json`: the line's writer and namespace, per network
/// the registry, and every migration's id, script and, per network, the head
/// it is applied onto.
abstract contract BuildMigrationsScript is Script {
    /// @return The address that writes the line.
    function writer() internal pure virtual returns (address);

    /// @return The line's namespace.
    function namespace() internal pure virtual returns (bytes32);

    /// @return Every network the line is on.
    function lineNetworks() internal pure virtual returns (SupportedNetwork[] memory);

        LibScriptDeclarations.validate(paths, declarations);
        return (paths, declarations);
    }

    function chainEntry(string memory chainsKey, ScriptDeclaration memory declared, uint256 chainId)
        internal
        returns (string memory)
    {
        string memory id = vm.toString(chainId);
        string memory key = string.concat(chainsKey, ".", id);
        return vm.serializeString(chainsKey, id, vm.serializeBytes32(key, "onto", declared.onto));
    }

    function chainsJson(
        string memory chainsKey,
        ScriptDeclaration[][] memory declarations,
        SupportedNetwork[] memory networks,
        uint256 index
    ) internal returns (string memory) {
        string memory chains;
        for (uint256 n = 0; n < networks.length; n++) {
            chains = chainEntry(chainsKey, declarations[n][index], networks[n].chainId);
        }
        return chains;
    }

    function migrationJson(
        uint256 index,
        string memory path,
        ScriptDeclaration[][] memory declarations,
        SupportedNetwork[] memory networks
    ) internal returns (string memory) {
        string memory key = string.concat("migrations.", vm.toString(index));
        string memory chains = chainsJson(string.concat(key, ".chains"), declarations, networks, index);
        vm.serializeBytes32(key, "id", declarations[0][index].id);
        vm.serializeString(key, "script", path);
        return vm.serializeString(key, "chains", chains);
    }

    function networksJson(SupportedNetwork[] memory networks) internal returns (string memory json) {
        if (networks.length == 0) revert NoDeploymentNetworks();
        for (uint256 i = 0; i < networks.length; i++) {
            string memory key = string.concat("networks.", vm.toString(networks[i].chainId));
            vm.serializeString(key, "network", networks[i].name);
            json = vm.serializeString(
                "networks",
                vm.toString(networks[i].chainId),
                vm.serializeAddress(key, "registry", LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS)
            );
        }
    }

    /// @notice `migrations.json` for the scripts in `dir`.
    /// @param dir The directory.
    /// @return The JSON.
    function renderDir(string memory dir) public returns (string memory) {
        return renderFor(dir, lineNetworks());
    }

    /// @dev `migrations.json` for the scripts in `dir` on `networks`; reverts on no network.
    function renderFor(string memory dir, SupportedNetwork[] memory networks) internal returns (string memory) {
        if (networks.length == 0) revert NoDeploymentNetworks();
        string[] memory paths;
        ScriptDeclaration[][] memory declarations = new ScriptDeclaration[][](networks.length);
        for (uint256 n = 0; n < networks.length; n++) {
            (paths, declarations[n]) = discover(dir, networks[n].chainId);
        }
        string[] memory rows = new string[](paths.length);
        for (uint256 i = 0; i < paths.length; i++) {
            rows[i] = migrationJson(i, paths[i], declarations, networks);
        }
        vm.serializeUint("root", "version", 2);
        vm.serializeBytes32("root", "genesis", MIGRATION_HEAD_GENESIS);
        vm.serializeAddress("root", "writer", writer());
        vm.serializeBytes32("root", "namespace", namespace());
        vm.serializeString("root", "networks", networksJson(networks));
        return vm.serializeString("root", "migrations", rows);
    }

    /// @notice Write the render of `dir` to `path`.
    /// @param dir The directory.
    /// @param path The file.
    function runTo(string memory dir, string memory path) public {
        vm.writeJson(renderDir(dir), path);
    }

    /// @notice Write `migrations.json`.
    function run() external {
        runTo(SCRIPTS, PATH);
    }
}
