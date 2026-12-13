// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    NetworkDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployDeclarationChecks} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {RainDeployVerifySnapshotBase} from "../../../src/abstract/RainDeployVerifySnapshotBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

/// A declaration of `count` Zoltu suites, each but the first embedding and depending on the first.
contract RainDeployChecksScalingHarness is RainDeployVerifySnapshotBase, RainDeployDeclarationChecks {
    uint256 internal sCount = 2;

    function root() internal pure returns (bytes memory) {
        return bytes.concat(hex"7f", keccak256("rain.deploy.scaling.root"), hex"00");
    }

    function creationCode(bytes memory runtime) internal pure returns (bytes memory) {
        return bytes.concat(hex"60", bytes1(uint8(runtime.length)), hex"80600b6000396000f3", runtime);
    }

    function suiteAt(uint256 i, string[] memory networks) internal pure returns (DeploySuite memory) {
        address rootAddress = LibRainDeploy.zoltuAddress(creationCode(root()));
        bytes memory runtime =
            i == 0 ? root() : bytes.concat(hex"73", bytes20(rootAddress), hex"7f", bytes32(i), hex"00");
        NetworkDependency[] memory dependencies = new NetworkDependency[](i == 0 ? 0 : 1);
        if (i != 0) {
            dependencies[0] = NetworkDependency({
                networks: networks, dependency: DeployDependency({deployedAddress: rootAddress, runtimeCode: root()})
            });
        }
        bytes memory code = creationCode(runtime);
        return DeploySuite({
            networks: new string[](0),
            suite: string.concat("scaling@", vm.toString(i)),
            creationCode: code,
            storedDeployedAddress: LibRainDeploy.zoltuAddress(code),
            storedBytecodeHash: keccak256(runtime),
            storedRuntimeCode: runtime,
            artifactPath: "",
            dependencies: dependencies,
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            describedByMeta: ""
        });
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployDeclaration.extend(d);
        DeploySuite[] memory suites = new DeploySuite[](sCount);
        for (uint256 i = 0; i < sCount; i++) {
            suites[i] = suiteAt(i, d.networks);
        }
        LibRainDeployDeclaration.addReleased(d, suites);
        return d;
    }

    function setCount(uint256 count) external {
        sCount = count;
    }

    function internalConsistencyGas() external returns (uint256) {
        DeployDeclaration memory d = declaration();
        DeploySuite[] memory suites = allSuites(d);
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        LibRainDeployDeclaration.buildIndex(d, index);
        uint256 start = gasleft();
        for (uint256 i = 0; i < suites.length; i++) {
            checkInternallyConsistent(d, index, suites[i]);
        }
        return start - gasleft();
    }

    function embeddedDependenciesGas() external view returns (uint256) {
        DeployDeclaration memory d = declaration();
        uint256 start = gasleft();
        checkEmbeddedDeploymentsAreDependencies(d);
        return start - gasleft();
    }

    function dependencyRuntimeCodeGas() external view returns (uint256) {
        DeployDeclaration memory d = declaration();
        uint256 start = gasleft();
        checkDependencyRuntimeCodeIsKnown(d);
        checkDependenciesAreNonZeroAndUnique(d);
        return start - gasleft();
    }
}

/// @title RainDeployChecksScalingTest
/// @notice Doubling the suites at most doubles, with slack, what each per-suite check costs, so no check grows with
/// the square of the suites or carries one suite's memory into the next.
contract RainDeployChecksScalingTest is Test {
    uint256 constant SUITES = 16;

    /// Twice the suites cost at most this many tenths of the gas.
    uint256 constant LINEAR_TENTHS = 23;

    function gasAt(uint256 count, function() external returns (uint256) measure) internal returns (uint256) {
        RainDeployChecksScalingHarness(measure.address).setCount(count);
        return measure();
    }

    function checkLinear(function() external returns (uint256) measure) internal {
        uint256 single = gasAt(SUITES, measure);
        uint256 double = gasAt(SUITES * 2, measure);
        assertLe(double * 10, single * LINEAR_TENTHS);
    }

    function testInternalConsistencyScalesLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.internalConsistencyGas);
    }

    function testEmbeddedDependenciesScaleLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.embeddedDependenciesGas);
    }

    function testDependencyRuntimeCodeScalesLinearly() external {
        RainDeployChecksScalingHarness harness = new RainDeployChecksScalingHarness();
        checkLinear(harness.dependencyRuntimeCodeGas);
    }
}
