// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {RAIN_COPYRIGHT_TEXT, RAIN_SPDX_LICENSE_IDENTIFIER} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {
    DeployDeclaration,
    DeployDependency,
    NetworkDependency,
    DeploySuite,
    SnapshotFile
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {
    LibRainDeploySnapshot,
    RecordFacts,
    FrozenSnapshotDependencyHashesAmbiguous
} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";

contract LibRainDeploySnapshotDependencyHashesTest is Test {
    string constant ROOT = "fixture-lib/dependency-hashes";

    function zoltuDeclaration() internal pure returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        return d;
    }

    function dependencies() internal pure returns (NetworkDependency[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = "base";
        NetworkDependency[] memory deps = new NetworkDependency[](1);
        deps[0] = NetworkDependency(networks, DeployDependency(address(0xA0), keccak256(hex"01")));
        return deps;
    }

    function suite(NetworkDependency[] memory deps) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: "Record",
            creationCode: LibLazyBytes.inlined(type(MockDeployable).creationCode),
            storedDeployedAddress: address(0),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
            dependencies: LibLazyBytes.inlined(deps),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function writeSuite(string memory name, NetworkDependency[] memory deps)
        internal
        returns (string memory, string memory)
    {
        string memory root = string.concat(ROOT, "/", name);
        string memory path = LibRainDeployZoltuMechanism.writeSuiteSnapshot(
            zoltuDeclaration(),
            LibRainDeployDeclaration.emptyIndex(),
            vm,
            SnapshotFile(root, "0_1_0", "Record", RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT),
            suite(deps)
        );
        return (root, path);
    }

    function writeRecord(string memory name, string memory record) internal returns (string memory, string memory) {
        string memory root = string.concat(ROOT, "/", name);
        string memory path = string.concat(root, "/0_1_0/Record.sol");
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(string.concat(root, "/0_1_0"), true);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.writeFile(path, record);
        return (root, path);
    }

    function removeRoot(string memory root) internal {
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
    }

    function addressLine() internal pure returns (string memory) {
        return string.concat("address constant DEPLOYED_ADDRESS = address(", vm.toString(address(1)), ");\n");
    }

    function recorded(string memory path) internal view returns (bool) {
        return LibRainDeploySnapshot.recordedDependencyHashes(
            path, LibRainDeploySnapshot.recordLines(vm, path, vm.readFile(path))
        );
    }

    function facts(string memory path) internal view returns (RecordFacts memory) {
        return LibRainDeploySnapshot.recordedFacts(zoltuDeclaration(), vm, path);
    }

    function loaders(string memory path) internal view returns (string memory) {
        string[] memory paths = new string[](1);
        paths[0] = path;
        RecordFacts[] memory recordFacts = new RecordFacts[](1);
        recordFacts[0] = facts(path);
        return LibRainDeploySnapshot.releasedLoaders(vm, paths, recordFacts, zoltuDeclaration());
    }

    function imported(string memory path) internal view returns (string memory) {
        return LibRainDeploySnapshot.releasedImport(vm, path, facts(path));
    }

    /// The hex digits of the constant `name` declares in `source`, which MUST be declared exactly once.
    function declaredHex(string memory source, string memory name) internal pure returns (bytes memory) {
        string[] memory parts = vm.split(source, string.concat("\nbytes constant ", name, " ="));
        assertEq(parts.length, 2);
        string memory rest = vm.split(parts[1], "hex\"")[1];
        return vm.parseBytes(vm.split(rest, "\"")[0]);
    }

    function testTheWriterDeclaresDependencyHashesAndNoDependencies() external {
        (string memory root, string memory path) = writeSuite("written", dependencies());
        string memory source = vm.readFile(path);
        removeRoot(root);
        assertFalse(vm.contains(source, "bytes constant DEPENDENCIES ="));
        bytes memory encoded = declaredHex(source, "DEPENDENCY_HASHES");
        assertEq(encoded, LibRainDeploy.encodedDependencyHashes(dependencies()));
        assertEq(abi.encode(LibRainDeploy.decodedDependencyHashes(encoded)), abi.encode(dependencies()));
    }

    function testAWrittenRecordIsReleasedThroughItsDependencyHashes() external {
        (string memory root, string memory path) = writeSuite("released", dependencies());
        bool hashes = recorded(path);
        bool factsHashes = facts(path).dependencyHashes;
        string memory importText = imported(path);
        string memory loaderText = loaders(path);
        removeRoot(root);
        assertTrue(hashes);
        assertTrue(factsHashes);
        assertTrue(vm.contains(importText, "    DEPENDENCY_HASHES as Record_0_1_0_DEPENDENCY_HASHES"));
        assertFalse(vm.contains(importText, "    DEPENDENCIES as"));
        assertTrue(
            vm.contains(
                loaderText,
                "        if (i == 0) return LibRainDeploy.decodedDependencyHashes(Record_0_1_0_DEPENDENCY_HASHES);\n"
            )
        );
        assertFalse(vm.contains(loaderText, "decodedDependencies("));
    }

    function testADependenciesRecordIsReleasedThroughItsDependencies() external {
        (string memory root, string memory path) =
            writeRecord("dependencies", string.concat(addressLine(), "bytes constant DEPENDENCIES = hex\"00\";\n"));
        bool hashes = recorded(path);
        string memory importText = imported(path);
        string memory loaderText = loaders(path);
        removeRoot(root);
        assertFalse(hashes);
        assertEq(
            importText,
            "import {\n    DEPLOYED_ADDRESS as Record_0_1_0_DEPLOYED_ADDRESS,\n"
            "    BYTECODE_HASH as Record_0_1_0_BYTECODE_HASH,\n" "    CREATION_CODE as Record_0_1_0_CREATION_CODE,\n"
            "    RUNTIME_CODE as Record_0_1_0_RUNTIME_CODE,\n" "    DEPENDENCIES as Record_0_1_0_DEPENDENCIES\n"
            "} from \"./0_1_0/Record.sol\";\n\n"
        );
        assertTrue(
            vm.contains(
                loaderText, "        if (i == 0) return LibRainDeploy.decodedDependencies(Record_0_1_0_DEPENDENCIES);\n"
            )
        );
        assertFalse(vm.contains(loaderText, "DEPENDENCY_HASHES"));
    }

    function testADependencyHashesRecordIsReleasedThroughItsDependencyHashes() external {
        (string memory root, string memory path) = writeRecord(
            "dependency-hashes", string.concat(addressLine(), "bytes constant DEPENDENCY_HASHES = hex\"00\";\n")
        );
        string memory importText = imported(path);
        string memory loaderText = loaders(path);
        removeRoot(root);
        assertEq(
            importText,
            "import {\n    DEPLOYED_ADDRESS as Record_0_1_0_DEPLOYED_ADDRESS,\n"
            "    BYTECODE_HASH as Record_0_1_0_BYTECODE_HASH,\n" "    CREATION_CODE as Record_0_1_0_CREATION_CODE,\n"
            "    RUNTIME_CODE as Record_0_1_0_RUNTIME_CODE,\n"
            "    DEPENDENCY_HASHES as Record_0_1_0_DEPENDENCY_HASHES\n" "} from \"./0_1_0/Record.sol\";\n\n"
        );
        assertTrue(
            vm.contains(
                loaderText,
                "        if (i == 0) return LibRainDeploy.decodedDependencyHashes(Record_0_1_0_DEPENDENCY_HASHES);\n"
            )
        );
    }

    function checkRecorded(string memory name, string memory record, bool expected) internal {
        (string memory root, string memory path) = writeRecord(name, record);
        bool hashes = recorded(path);
        removeRoot(root);
        assertEq(hashes, expected);
    }

    function testADependencyHashesDeclarationIsRecorded() external {
        checkRecorded("declared", string.concat(addressLine(), "bytes constant DEPENDENCY_HASHES = hex\"00\";\n"), true);
        checkRecorded(
            "declared-wrapped",
            string.concat(addressLine(), "bytes constant DEPENDENCY_HASHES =\n    hex\"00\";\n"),
            true
        );
        checkRecorded(
            "declared-last", string.concat(addressLine(), "bytes constant DEPENDENCY_HASHES = hex\"00\";"), true
        );
    }

    function testDependencyHashesOutsideADeclarationIsNotRecorded() external {
        checkRecorded("none", addressLine(), false);
        checkRecorded(
            "block-commented",
            string.concat(
                addressLine(),
                "/*\nbytes constant DEPENDENCY_HASHES = hex\"00\";\n*/\nbytes constant DEPENDENCIES = hex\"00\";\n"
            ),
            false
        );
        checkRecorded(
            "line-commented",
            string.concat(
                addressLine(),
                "// bytes constant DEPENDENCY_HASHES = hex\"00\";\nbytes constant DEPENDENCIES = hex\"00\";\n"
            ),
            false
        );
        checkRecorded(
            "indented", string.concat(addressLine(), "    bytes constant DEPENDENCY_HASHES = hex\"00\";\n"), false
        );
    }

    function externalRecorded(string memory path) external view returns (bool) {
        return recorded(path);
    }

    function checkAmbiguous(string memory name, string memory declarations) internal {
        (string memory root, string memory path) = writeRecord(name, string.concat(addressLine(), declarations));
        vm.expectRevert(abi.encodeWithSelector(FrozenSnapshotDependencyHashesAmbiguous.selector, path));
        this.externalRecorded(path);
        removeRoot(root);
    }

    /// A record names its dependencies once, in one format.
    function testDependencyHashesBesideAnotherDependencyDeclarationIsRefused() external {
        checkAmbiguous(
            "twice", "bytes constant DEPENDENCY_HASHES = hex\"00\";\nbytes constant DEPENDENCY_HASHES = hex\"00\";\n"
        );
        checkAmbiguous(
            "with-dependencies",
            "bytes constant DEPENDENCY_HASHES = hex\"00\";\nbytes constant DEPENDENCIES = hex\"00\";\n"
        );
        checkAmbiguous(
            "with-network-dependencies",
            "bytes constant NETWORK_DEPENDENCIES = hex\"00\";\nbytes constant DEPENDENCY_HASHES = hex\"00\";\n"
        );
    }
}
