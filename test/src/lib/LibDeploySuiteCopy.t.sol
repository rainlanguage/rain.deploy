// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";
import {LibDeploySuiteCopy} from "../../../src/lib/LibDeploySuiteCopy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

contract LibDeploySuiteCopyTest is Test {
    function pointer(bytes memory b) internal pure returns (uint256 p) {
        assembly ("memory-safe") {
            p := b
        }
    }

    function freePointer() internal pure returns (uint256 p) {
        assembly ("memory-safe") {
            p := mload(0x40)
        }
    }

    function suiteWith(bytes memory code) internal view returns (DeploySuite memory suite) {
        suite.suite = "suite";
        suite.creationCode = LibLazyBytes.inlined(hex"6001");
        suite.storedDeployedAddress = address(0x1234);
        suite.storedBytecodeHash = keccak256(hex"02");
        suite.storedRuntimeCode = LibLazyBytes.inlined(hex"02");
        suite.artifactPath = "src/A.sol:A";
        suite.dependencies = LibLazyBytes.inlined(new NetworkDependency[](1));
        suite.dependencies.get()[0] = NetworkDependency({
            networks: new string[](2),
            dependency: DeployDependency({deployedAddress: address(0xD0), codeHash: keccak256(code)})
        });
        suite.dependencies.get()[0].networks[0] = "base";
        suite.dependencies.get()[0].networks[1] = "polygon";
        suite.mechanismData = LibLazyBytes.inlined(hex"03");
        suite.networks = new string[](1);
        suite.networks[0] = "base";
        suite.describedByMeta = LibLazyBytes.inlined(hex"04");
    }

    /// Every field is carried, and the creation code is the original's memory, not a copy of it.
    function testCopyCarriesEveryFieldAndSharesTheCreationCode() external view {
        DeploySuite memory suite = suiteWith(new bytes(0x6000));
        DeploySuite memory copied = LibDeploySuiteCopy.copy(suite);
        assertEq(
            abi.encode(LibEncodableDeploySuite.encodable(copied)),
            abi.encode(LibEncodableDeploySuite.encodable(suite)),
            "fields"
        );
        assertEq(pointer(copied.creationCode.get()), pointer(suite.creationCode.get()), "shared creation code");
    }

    /// Writing the copy's structs and arrays leaves the original as it was.
    function testCopyOwnsItsStructsAndArrays() external view {
        DeploySuite memory suite = suiteWith(hex"05");
        bytes memory before = abi.encode(LibEncodableDeploySuite.encodable(suite));
        DeploySuite memory copied = LibDeploySuiteCopy.copy(suite);
        copied.storedDeployedAddress = address(0xBEEF);
        copied.dependencies.get()[0].dependency.deployedAddress = address(0xBEEF);
        copied.dependencies.get()[0].dependency.codeHash = bytes32(uint256(0xBEEF));
        copied.dependencies.get()[0].networks[0] = "arbitrum";
        copied.dependencies.get()[0].networks = new string[](0);
        copied.networks[0] = "arbitrum";
        copied.networks = new string[](0);
        assertEq(abi.encode(LibEncodableDeploySuite.encodable(suite)), before, "original");
    }

    function addReleasedAllocation(uint256 codeLength) internal view returns (uint256) {
        bytes memory code = new bytes(codeLength);
        DeploySuite[] memory suites = new DeploySuite[](50);
        for (uint256 i = 0; i < suites.length; i++) {
            suites[i] = suiteWith(code);
            suites[i].mechanismData = LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData());
        }
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        uint256 start = freePointer();
        LibRainDeployDeclaration.addReleased(d, suites);
        return freePointer() - start;
    }

    /// Adding released suites that share a dependency allocates the same whatever the size of its code, so no suite
    /// holds its own copy of it.
    function testAddReleasedAllocationIsIndependentOfSharedCodeLength() external view {
        assertEq(addReleasedAllocation(0x6000), addReleasedAllocation(0x20));
    }
}
