// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, NetworkDependency, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploySnapshot, ReleasedLibHeader} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {RAIN_COPYRIGHT_TEXT, RAIN_SPDX_LICENSE_IDENTIFIER} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

contract LibRainDeploySnapshotWriteReleasedSuitesLibMemoryTest is Test {
    string constant ROOT = "fixture-lib/write-released-suites-lib-memory";
    string constant CONTRACT = "Record";
    uint256 constant RECORDS = 8;
    uint256 constant CODE_BYTES = 0x8000;

    function declaration() internal pure returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        return d;
    }

    function template() internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: "record",
            creationCode: LibLazyBytes.empty(),
            storedDeployedAddress: address(0),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "src/concrete/Record.sol:Record",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.empty(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// Records of real size, so the record text dominates what each one allocates.
    function recordRoot(string memory root) internal pure returns (string memory) {
        return string.concat(root, "/record");
    }

    function libDir(string memory root) internal pure returns (string memory) {
        return string.concat(root, "/lib");
    }

    function writeRecords(string memory root) internal returns (string[] memory) {
        if (vm.exists(root)) {
            //forge-lint: disable-next-line(unsafe-cheatcode)
            vm.removeDir(root, true);
        }
        string memory code = vm.replace(vm.toString(new bytes(CODE_BYTES)), "0x", "");
        string memory text = string.concat(
            "address constant DEPLOYED_ADDRESS = address(",
            vm.toString(address(1)),
            ");\n\nbytes constant CREATION_CODE =\n    hex\"",
            code,
            "\";\n"
        );
        string[] memory paths = new string[](RECORDS);
        for (uint256 i = 0; i < RECORDS; i++) {
            string memory dir = string.concat(recordRoot(root), "/0_0_", vm.toString(i + 1));
            paths[i] = string.concat(dir, "/", CONTRACT, ".sol");
            //forge-lint: disable-next-line(unsafe-cheatcode)
            vm.createDir(dir, true);
            //forge-lint: disable-next-line(unsafe-cheatcode)
            vm.writeFile(paths[i], text);
        }
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(libDir(root), true);
        return paths;
    }

    function freeMemoryPointer() internal pure returns (uint256) {
        uint256 pointer;
        assembly ("memory-safe") {
            pointer := mload(0x40)
        }
        return pointer;
    }

    function writeReleasedSuitesLibMemory(string memory root) external returns (uint256, uint256) {
        string memory dir = libDir(root);
        string memory records = recordRoot(root);
        DeploySuite memory suite = template();
        DeployDeclaration memory d = declaration();
        string memory importPath = LibRainDeploySnapshot.suitesImportPathInThisRepo();
        uint256 start = freeMemoryPointer();
        string memory path =
            LibRainDeploySnapshot.writeReleasedSuitesLib(vm, dir, records, CONTRACT, suite, d, importPath);
        return (freeMemoryPointer() - start, bytes(path).length);
    }

    function writeReleasedSuitesLibsGas(string memory root, uint256 libs) external returns (uint256, uint256) {
        string[] memory names = new string[](libs);
        DeploySuite[] memory templates = new DeploySuite[](libs);
        for (uint256 i = 0; i < libs; i++) {
            names[i] = CONTRACT;
            templates[i] = template();
        }
        DeployDeclaration memory d = declaration();
        ReleasedLibHeader memory header = ReleasedLibHeader(RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT);
        string[][] memory paths = LibRainDeploySnapshot.recordPathsForContracts(vm, recordRoot(root), names);
        string memory importPath = LibRainDeploySnapshot.suitesImportPathInThisRepo();
        uint256 first = 0;
        uint256 last = 0;
        for (uint256 i = 0; i < libs; i++) {
            uint256 gas = gasleft();
            LibRainDeploySnapshot.writeReleasedSuitesLib(
                vm, libDir(root), paths[i], names[i], header, templates[i], d, importPath
            );
            gas -= gasleft();
            if (i == 0) {
                first = gas;
            }
            last = gas;
        }
        return (first, last);
    }

    /// Memory gas is quadratic in one frame's allocations, so a lib that kept its scratch would charge every later lib for it.
    function testWriteReleasedSuitesLibAllocatesOnlyItsPath() external {
        string memory root = string.concat(ROOT, "/alone");
        writeRecords(root);
        (uint256 written, uint256 pathLength) = this.writeReleasedSuitesLibMemory(root);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertEq(written, 0x20 + ((pathLength + 0x1f) & ~uint256(0x1f)));
    }

    function testLaterReleasedSuitesLibCostsNoMoreThanTheFirst() external {
        string memory root = string.concat(ROOT, "/sequence");
        writeRecords(root);
        (uint256 first, uint256 last) = this.writeReleasedSuitesLibsGas(root, 16);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertLe(last, first);
    }
}
