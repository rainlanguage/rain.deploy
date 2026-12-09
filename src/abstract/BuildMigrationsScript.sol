// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {MIGRATION_HEAD_GENESIS} from "../interface/IMigrationRegistryV5.sol";
import {IMigrationScript, ScriptDeclaration} from "../interface/IMigrationScript.sol";
import {LibMigrationRegistryDeploy} from "../generated/LibMigrationRegistryDeploy.sol";
import {SupportedNetwork} from "../lib/LibRainDeploy.sol";
import {LibScriptDeclarations} from "../lib/LibScriptDeclarations.sol";

/// @notice The scripts directory holds a directory, whose scripts discovery does not read.
/// @param path The directory's path.
error ScriptsSubdirectory(string path);

/// @notice No contract in a script file declares itself.
/// @param script The script's path.
error NoDeclaration(string script);

/// @notice A script file has no build artifacts: `forge build` has not compiled it.
/// @param script The script's path.
error ScriptNotBuilt(string script);

/// @notice More than one contract in a script file declares itself.
/// @param script The script's path.
error ManyDeclarations(string script);

/// @notice The deployment network catalogue is empty, so the manifest would list
/// no network and no chain.
error NoDeploymentNetworks();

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

    string internal constant PATH = "migrations.json";
    string internal constant SCRIPTS = "script";
    string internal constant SUFFIX = ".s.sol";

    function endsWith(string memory text, string memory suffix) internal pure returns (bool) {
        bytes memory textBytes = bytes(text);
        bytes memory suffixBytes = bytes(suffix);
        if (textBytes.length < suffixBytes.length) return false;
        for (uint256 i = 0; i < suffixBytes.length; i++) {
            if (textBytes[textBytes.length - suffixBytes.length + i] != suffixBytes[i]) return false;
        }
        return true;
    }

    function basename(string memory path) internal pure returns (string memory) {
        bytes memory pathBytes = bytes(path);
        uint256 start = 0;
        for (uint256 i = 0; i < pathBytes.length; i++) {
            if (pathBytes[i] == "/") start = i + 1;
        }
        bytes memory nameBytes = new bytes(pathBytes.length - start);
        for (uint256 i = 0; i < nameBytes.length; i++) {
            nameBytes[i] = pathBytes[start + i];
        }
        return string(nameBytes);
    }

    function stem(string memory name, uint256 suffixLength) internal pure returns (string memory) {
        bytes memory nameBytes = bytes(name);
        bytes memory stemBytes = new bytes(nameBytes.length - suffixLength);
        for (uint256 i = 0; i < stemBytes.length; i++) {
            stemBytes[i] = nameBytes[i];
        }
        return string(stemBytes);
    }

    /// @dev Byte order, a strict prefix first.
    function before(string memory left, string memory right) internal pure returns (bool) {
        bytes memory leftBytes = bytes(left);
        bytes memory rightBytes = bytes(right);
        uint256 shorter = leftBytes.length < rightBytes.length ? leftBytes.length : rightBytes.length;
        for (uint256 i = 0; i < shorter; i++) {
            if (leftBytes[i] != rightBytes[i]) return leftBytes[i] < rightBytes[i];
        }
        return leftBytes.length < rightBytes.length;
    }

    /// @dev `names` in `before` order, whatever order the filesystem lists.
    function sorted(string[] memory names) internal pure returns (string[] memory) {
        for (uint256 i = 1; i < names.length; i++) {
            string memory name = names[i];
            uint256 at = i;
            while (at > 0 && before(name, names[at - 1])) {
                names[at] = names[at - 1];
                at--;
            }
            names[at] = name;
        }
        return names;
    }

    /// @dev Each `.s.sol` in `dir`, by file name; reverts on any directory in `dir`.
    function scriptNames(string memory dir) internal view returns (string[] memory) {
        Vm.DirEntry[] memory entries = vm.readDir(dir, 1);
        string[] memory names = new string[](entries.length);
        uint256 count = 0;
        for (uint256 entry = 0; entry < entries.length; entry++) {
            if (entries[entry].isDir) revert ScriptsSubdirectory(entries[entry].path);
            if (!endsWith(entries[entry].path, SUFFIX)) continue;
            names[count++] = basename(entries[entry].path);
        }
        assembly ("memory-safe") {
            mstore(names, count)
        }
        return sorted(names);
    }

    /// @dev The declaration of the one contract in `name`'s artifacts that declares itself on `chainId`.
    function declaring(string memory path, string memory name, uint256 chainId)
        internal
        returns (ScriptDeclaration memory)
    {
        string memory built = string.concat("out/", name);
        if (!vm.exists(built)) revert ScriptNotBuilt(path);
        Vm.DirEntry[] memory artifacts = vm.readDir(built, 1);
        address found;
        ScriptDeclaration memory declared;
        for (uint256 index = 0; index < artifacts.length; index++) {
            string memory artifact = basename(artifacts[index].path);
            if (!endsWith(artifact, ".json")) continue;
            string memory contractId = string.concat(name, ":", stem(artifact, 5));
            if (vm.parseJsonBytes(vm.readFile(artifacts[index].path), ".bytecode.object").length == 0) continue;
            address instance = vm.deployCode(contractId);
            try IMigrationScript(instance).declaration(chainId) returns (ScriptDeclaration memory candidate) {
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
        string[] memory names = scriptNames(dir);
        string[] memory paths = new string[](names.length);
        ScriptDeclaration[] memory declarations = new ScriptDeclaration[](names.length);
        for (uint256 i = 0; i < names.length; i++) {
            paths[i] = string.concat(dir, "/", names[i]);
            declarations[i] = declaring(paths[i], names[i], chainId);
        }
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
