// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    NetworkDependency
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployDeclarationChecks} from "../../src/abstract/RainDeployDeclarationChecks.sol";
import {RainDeployVerifySnapshotBase} from "../../src/abstract/RainDeployVerifySnapshotBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";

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
                networks: networks,
                dependency: DeployDependency({deployedAddress: rootAddress, codeHash: keccak256(root())})
            });
        }
        bytes memory code = creationCode(runtime);
        return DeploySuite({
            networks: new string[](0),
            suite: string.concat("scaling@", vm.toString(i)),
            creationCode: LibLazyBytes.inlined(code),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(code),
            storedBytecodeHash: keccak256(runtime),
            storedRuntimeCode: LibLazyBytes.inlined(runtime),
            artifactPath: "",
            dependencies: LibLazyBytes.inlined(dependencies),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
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

