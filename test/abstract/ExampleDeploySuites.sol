// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {
    NetworkDependency,
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {
    BYTECODE_HASH as CONFIG_REGISTRY_BYTECODE_HASH,
    CREATION_CODE as CONFIG_REGISTRY_CREATION_CODE,
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_DEPLOYED_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "../../src/generated/candidate/ConfigRegistry.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployableV2} from "../concrete/MockDeployableV2.sol";

/// @title ExampleDeploySuites
/// @notice A deploy repo's released suites, as the verification abstracts see
/// them: two `ConfigRegistry` releases over the real
/// `src/generated/candidate/ConfigRegistry.sol` build output and two
/// `MockDeployableV2` releases at a second address. A second address makes a
/// loop that stops at the first entry visible; two releases of one creation
/// code make a lookup that confuses them visible.
abstract contract ExampleDeploySuites is RainDeploySuitesBase {
    /// Adds `exampleReleased()` to `d`.
    /// @param d The declaration, mutated.
    function addExample(DeployDeclaration memory d) internal view {
        LibRainDeployDeclaration.addReleased(d, exampleReleased());
    }

    function exampleReleased() internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = new DeploySuite[](4);
        suites[0] = configRegistry("config-registry@0_0_1");
        suites[1] = secondAddress("second-address");
        suites[2] = configRegistry("config-registry@0_0_2");
        suites[3] = secondAddress("second-address@0_0_2");
        return suites;
    }

    function configRegistry(string memory key) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: key,
            creationCode: LibLazyBytes.inlined(CONFIG_REGISTRY_CREATION_CODE),
            storedDeployedAddress: CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            storedBytecodeHash: CONFIG_REGISTRY_BYTECODE_HASH,
            storedRuntimeCode: LibLazyBytes.inlined(CONFIG_REGISTRY_RUNTIME_CODE),
            artifactPath: "src/concrete/ConfigRegistry.sol:ConfigRegistry",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function secondAddress(string memory key) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: key,
            creationCode: LibLazyBytes.inlined(type(MockDeployableV2).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode),
            storedBytecodeHash: keccak256(type(MockDeployableV2).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployableV2).runtimeCode),
            artifactPath: "test/concrete/MockDeployableV2.sol:MockDeployableV2",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }
}
