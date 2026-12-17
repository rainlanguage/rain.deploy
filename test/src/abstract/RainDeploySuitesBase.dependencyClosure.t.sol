// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {RAIN_COPYRIGHT_TEXT, RAIN_SPDX_LICENSE_IDENTIFIER} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeployMechanismHandler,
    DeploySuite,
    RainDeploySuitesBase,
    SnapshotFile
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeploySnapshot} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";

contract RainDeploySuitesBaseDependencyClosureTest is RainDeploySuitesBase, Test {
    string constant ROOT = "fixture-lib/write-suite-snapshot-closure";
    address constant SUBJECT = address(0x5000);
    address constant A = address(0xa000);
    address constant B = address(0xb000);

    /// Zoltu, but its snapshot places the suite's dependency closure first, as a mechanism whose snapshot deploys
    /// the suite locally does.
    function closureSnapshotMechanism() internal pure returns (DeployMechanismHandler memory) {
        DeployMechanismHandler memory handler = LibRainDeployZoltuMechanism.handler();
        handler.writeSuiteSnapshot = closureThenSnapshot;
        return handler;
    }

    function closureThenSnapshot(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        Vm fileVm,
        SnapshotFile memory file,
        DeploySuite memory suite
    ) internal returns (string memory) {
        LibRainDeployDeclaration.etchDependencyClosure(
            LocalDeployContext({d: d, index: index, vm: fileVm, network: suite.networks[0]}),
            suite,
            LibRainDeployDeclaration.recordedOnly(d, suite)
        );
        return LibRainDeployZoltuMechanism.writeSuiteSnapshot(d, index, fileVm, file, suite);
    }

    function creationCodeOf(address salt) internal pure returns (bytes memory) {
        return bytes.concat(type(MockDeployable).creationCode, bytes20(salt));
    }

    function placedAt(address salt) internal pure returns (address) {
        return LibRainDeploy.zoltuAddress(creationCodeOf(salt));
    }

    /// Distinct creation code per suite, so each snapshot's Zoltu deploy lands at its own address.
    function suiteAt(string memory key, address salt, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            key,
            creationCodeOf(salt),
            type(MockDeployable).runtimeCode,
            "test/concrete/MockDeployable.sol:MockDeployable"
        );
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, suite.networks));
        return suite;
    }

    function deps(address at, bytes memory code) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory list = new DeployDependency[](1);
        list[0] = DeployDependency({deployedAddress: at, codeHash: keccak256(code)});
        return list;
    }

    /// Release `a` depends on nothing, release `b` on `a`, release `subject` on `b`.
    function declaration() internal pure override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.addMechanism(d, closureSnapshotMechanism());
        d.released = new DeploySuite[](3);
        d.released[0] = suiteAt("a@0_0_1", A, new DeployDependency[](0));
        d.released[1] = suiteAt("b@0_0_1", B, deps(placedAt(A), type(MockDeployable).runtimeCode));
        d.released[2] = suiteAt("subject@0_0_1", SUBJECT, deps(placedAt(B), type(MockDeployable).runtimeCode));
        return d;
    }

    function snapshotFile(string memory root, uint256 i) internal pure returns (SnapshotFile memory) {
        return SnapshotFile(
            root, "0_1_0", string.concat("Suite", vm.toString(i)), RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT
        );
    }

    function pointer(DeploySuite[] memory list) internal pure returns (uint256) {
        uint256 at;
        assembly ("memory-safe") {
            at := list
        }
        return at;
    }

    function pointer(address[][] memory list) internal pure returns (uint256) {
        uint256 at;
        assembly ("memory-safe") {
            at := list
        }
        return at;
    }

    function testSnapshotLoopOverEverySuiteBuildsTheSharedIndexOnce() external {
        string memory root = string.concat(ROOT, "/loop");
        DeployDeclaration memory d = declaration();
        DeploySuite[] memory suites = allSuites(d);
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        uint256 writtenOverTheBuiltIndex = 0;

        for (uint256 i = 0; i < suites.length; i++) {
            bool built = index.built;
            uint256 builtSuites = pointer(index.suites);
            uint256 builtRecorded = pointer(index.recorded);
            writeSuiteSnapshot(d, index, vm, snapshotFile(root, i), suites[i]);
            if (built) {
                writtenOverTheBuiltIndex++;
                assertEq(pointer(index.suites), builtSuites);
                assertEq(pointer(index.recorded), builtRecorded);
            }
        }
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertTrue(index.built);
        assertEq(writtenOverTheBuiltIndex, suites.length - 1);
        assertEq(index.suites.length, suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            assertEq(index.suites[i].suite, suites[i].suite);
        }
        assertEq(placedAt(A).code, type(MockDeployable).runtimeCode);
        assertEq(placedAt(B).code, type(MockDeployable).runtimeCode);
    }

    function testSnapshotReachingTheClosureBuildsTheCallersIndex() external {
        string memory root = string.concat(ROOT, "/caller");
        DeployDeclaration memory d = declaration();
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();

        writeSuiteSnapshot(d, index, vm, snapshotFile(root, 0), d.released[2]);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertEq(placedAt(B).code, type(MockDeployable).runtimeCode);
        assertEq(placedAt(A).code, type(MockDeployable).runtimeCode);
        assertTrue(index.built);
        assertEq(index.suites.length, 3);
    }

    function freeMemoryPointer() internal pure returns (uint256) {
        uint256 at;
        assembly ("memory-safe") {
            at := mload(0x40)
        }
        return at;
    }

    function testSnapshotWriteAllocatesOnlyItsPath() external {
        string memory root = string.concat(ROOT, "/memory");
        DeployDeclaration memory d = declaration();
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        LibRainDeployDeclaration.buildIndex(d, index);
        SnapshotFile memory file = snapshotFile(root, 0);

        uint256 start = freeMemoryPointer();
        string memory path = writeSuiteSnapshot(d, index, vm, file, d.released[2]);
        uint256 allocated = freeMemoryPointer() - start;
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertEq(allocated, 0x20 + ((bytes(path).length + 0x1f) & ~uint256(0x1f)));
        assertEq(path, LibRainDeploySnapshot.pathForSnapshot(root, file.dir, file.contractName));
    }
}
