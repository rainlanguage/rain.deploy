// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, NetworkDependency, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {DependencyShape, LibRainDeploySnapshot} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

contract LibRainDeploySnapshotDependencyShapeTest is Test {
    string constant ROOT = "fixture-lib/dependency-shape";

    string constant NETWORKLESS = "bytes constant DEPENDENCIES = hex\"00\";\n";
    string constant PER_NETWORK = "bytes constant NETWORK_DEPENDENCIES = hex\"00\";\n";
    string constant WITH_NETWORKS = "bytes constant DEPENDENCIES_WITH_NETWORKS = hex\"00\";\n";

    function declaration() internal pure returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        return d;
    }

    function record(string memory dependencies) internal pure returns (string memory) {
        return
            string.concat("address constant DEPLOYED_ADDRESS = address(", vm.toString(address(1)), ");\n", dependencies);
    }

    function writeRecord(string memory name, string memory source) internal returns (string memory, string memory) {
        string memory dir = string.concat(ROOT, "/", name);
        string memory path = string.concat(dir, "/0_1_0/Record.sol");
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(string.concat(dir, "/0_1_0"), true);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.writeFile(path, source);
        return (dir, path);
    }

    function removeRecord(string memory dir) internal {
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);
    }

    function shapeOf(string memory source) internal pure returns (DependencyShape) {
        return
            LibRainDeploySnapshot.recordedDependencyShape(LibRainDeploySnapshot.recordLines(vm, "Record.sol", source));
    }

    function externalReleasedSuiteEntry(string memory path) external view returns (string memory) {
        DeploySuite memory template = DeploySuite({
            suite: "Record",
            creationCode: "",
            storedDeployedAddress: address(0),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: "",
            artifactPath: "",
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            networks: new string[](0),
            describedByMeta: ""
        });
        return LibRainDeploySnapshot.releasedSuiteEntry(vm, 0, path, template, declaration());
    }

    function externalReleasedImportBlock(string memory path) external view returns (string memory) {
        string[] memory paths = new string[](1);
        paths[0] = path;
        return LibRainDeploySnapshot.releasedImportBlock(vm, paths, declaration());
    }

    function released(string memory name, string memory dependencies) internal returns (string memory, string memory) {
        (string memory dir, string memory path) = writeRecord(name, record(dependencies));
        string memory entry = this.externalReleasedSuiteEntry(path);
        string memory imports = this.externalReleasedImportBlock(path);
        removeRecord(dir);
        return (entry, imports);
    }

    function testARecordDeclaringDependenciesIsNetworkless() external pure {
        assertEq(uint256(shapeOf(record(NETWORKLESS))), uint256(DependencyShape.Networkless));
        assertEq(uint256(shapeOf(record(""))), uint256(DependencyShape.Networkless));
    }

    function testARecordDeclaringNetworkDependenciesIsPerNetwork() external pure {
        assertEq(uint256(shapeOf(record(PER_NETWORK))), uint256(DependencyShape.PerNetwork));
    }

    function testARecordDeclaringDependenciesWithNetworksIsWithNetworks() external pure {
        assertEq(uint256(shapeOf(record(WITH_NETWORKS))), uint256(DependencyShape.WithNetworks));
    }

    /// A commented-out declaration is no declaration.
    function testACommentedOutDeclarationIsNotTheShape() external pure {
        assertEq(
            uint256(shapeOf(record(string.concat("/*\n", WITH_NETWORKS, "*/\n", PER_NETWORK)))),
            uint256(DependencyShape.PerNetwork)
        );
        assertEq(uint256(shapeOf(record(string.concat("// ", PER_NETWORK)))), uint256(DependencyShape.Networkless));
    }

    function testANetworklessRecordIsReleasedOnTheGivenNetworks() external {
        (string memory entry, string memory imports) = released("networkless", NETWORKLESS);
        assertTrue(
            vm.contains(
                entry, "            dependencies: LibRainDeploy.onNetworks(Record_0_1_0_DEPENDENCIES, networks),\n"
            )
        );
        assertTrue(vm.contains(imports, "    DEPENDENCIES as Record_0_1_0_DEPENDENCIES"));
        assertFalse(vm.contains(imports, "NETWORK_DEPENDENCIES"));
        assertFalse(vm.contains(imports, "DEPENDENCIES_WITH_NETWORKS"));
    }

    function testAPerNetworkRecordIsReleasedMergedFromPerNetwork() external {
        (string memory entry, string memory imports) = released("per-network", PER_NETWORK);
        assertTrue(
            vm.contains(
                entry, "            dependencies: LibRainDeploy.fromPerNetwork(Record_0_1_0_NETWORK_DEPENDENCIES),\n"
            )
        );
        assertTrue(vm.contains(imports, "    NETWORK_DEPENDENCIES as Record_0_1_0_NETWORK_DEPENDENCIES"));
        assertFalse(vm.contains(imports, "DEPENDENCIES_WITH_NETWORKS"));
    }

    function testAWithNetworksRecordIsReleasedDecoded() external {
        (string memory entry, string memory imports) = released("with-networks", WITH_NETWORKS);
        assertTrue(
            vm.contains(
                entry,
                "            dependencies: abi.decode(Record_0_1_0_DEPENDENCIES_WITH_NETWORKS, (NetworkDependency[])),\n"
            )
        );
        assertTrue(vm.contains(imports, "    DEPENDENCIES_WITH_NETWORKS as Record_0_1_0_DEPENDENCIES_WITH_NETWORKS"));
        assertFalse(vm.contains(imports, "NETWORK_DEPENDENCIES"));
    }
}
