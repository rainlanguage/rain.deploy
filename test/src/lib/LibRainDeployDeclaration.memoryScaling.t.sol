// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LazyBytes, LazyDependencies, LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployMemory} from "../../../src/lib/LibRainDeployMemory.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

uint256 constant LARGE_CODE_SIZE = 0x6000;

contract LibRainDeployDeclarationMemoryScalingTest is Test {
    function largeCode(uint256) internal pure returns (bytes memory) {
        return new bytes(LARGE_CODE_SIZE);
    }

    function smallCode(uint256) internal pure returns (bytes memory) {
        return hex"00";
    }

    function noDependencies(uint256) internal pure returns (NetworkDependency[] memory) {
        return new NetworkDependency[](0);
    }

    function mechanismData(uint256) internal pure returns (bytes memory) {
        return LibRainDeployZoltuMechanism.mechanismData();
    }

    function declarationOf(uint256 count, function(uint256) internal pure returns (bytes memory) code)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployDeclaration.extend(d);
        DeploySuite[] memory suites = new DeploySuite[](count);
        for (uint256 i = 0; i < count; i++) {
            suites[i] = DeploySuite({
                suite: "mock-scaling",
                creationCode: LazyBytes(code, i),
                storedDeployedAddress: address(0),
                storedBytecodeHash: bytes32(0),
                storedRuntimeCode: LazyBytes(code, i),
                artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
                dependencies: LazyDependencies(noDependencies, i),
                mechanismData: LazyBytes(mechanismData, i),
                networks: new string[](0),
                describedByMeta: LibLazyBytes.empty()
            });
        }
        LibRainDeployDeclaration.addReleased(d, suites);
        return d;
    }

    function growth(uint256 count, function(uint256) internal pure returns (bytes memory) code)
        internal
        view
        returns (uint256)
    {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        declarationOf(count, code);
        uint256 grown = LibRainDeployMemory.freeMemoryPointer() - pointer;
        LibRainDeployMemory.reclaim(pointer);
        return grown;
    }

    /// Doubling the suites doubles what the declaration adds, and the size of the suites' code changes none of it.
    function testDeclarationMemoryIsLinearInSuitesAndHoldsNoCode() external view {
        uint256 n = 16;
        uint256 none = growth(0, largeCode);
        uint256 single = growth(n, largeCode) - none;
        assertApproxEqRel(growth(2 * n, largeCode) - none, 2 * single, 0.01e18);
        assertEq(growth(n, largeCode), growth(n, smallCode));
    }
}
