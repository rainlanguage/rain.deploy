// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeploySuite, ExternalDeployment} from "../../src/abstract/RainDeploySuitesBase.sol";
import {RetiredContract} from "../../src/abstract/BuildScript.sol";
import {NetworkDependency} from "../../src/lib/LibRainDeploy.sol";
import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";

/// A `DeploySuite` with every lazy field loaded, so it crosses an external call and compares by `abi.encode`.
struct EncodableDeploySuite {
    string suite;
    bytes creationCode;
    address storedDeployedAddress;
    bytes32 storedBytecodeHash;
    bytes storedRuntimeCode;
    string artifactPath;
    NetworkDependency[] dependencies;
    bytes mechanismData;
    string[] networks;
    bytes describedByMeta;
}

/// An `ExternalDeployment` whose runtime code crosses an external call.
struct EncodableExternalDeployment {
    address deployedAddress;
    bytes32 codeHash;
    bytes runtimeCode;
}

/// A `RetiredContract` whose template crosses an external call.
struct EncodableRetiredContract {
    string contractName;
    EncodableDeploySuite template;
}

using LibEncodableDeploySuite for EncodableDeploySuite global;

library LibEncodableDeploySuite {
    function encodable(DeploySuite memory suite) internal view returns (EncodableDeploySuite memory) {
        return EncodableDeploySuite({
            suite: suite.suite,
            creationCode: suite.creationCode.get(),
            storedDeployedAddress: suite.storedDeployedAddress,
            storedBytecodeHash: suite.storedBytecodeHash,
            storedRuntimeCode: suite.storedRuntimeCode.get(),
            artifactPath: suite.artifactPath,
            dependencies: suite.dependencies.get(),
            mechanismData: suite.mechanismData.get(),
            networks: suite.networks,
            describedByMeta: suite.describedByMeta.get()
        });
    }

    function encodable(DeploySuite[] memory suites) internal view returns (EncodableDeploySuite[] memory) {
        EncodableDeploySuite[] memory out = new EncodableDeploySuite[](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            out[i] = encodable(suites[i]);
        }
        return out;
    }

    function encodable(RetiredContract[] memory retired) internal view returns (EncodableRetiredContract[] memory) {
        EncodableRetiredContract[] memory out = new EncodableRetiredContract[](retired.length);
        for (uint256 i = 0; i < retired.length; i++) {
            out[i] = EncodableRetiredContract(retired[i].contractName, encodable(retired[i].template));
        }
        return out;
    }

    function lazy(EncodableRetiredContract[] memory retired) internal pure returns (RetiredContract[] memory) {
        RetiredContract[] memory out = new RetiredContract[](retired.length);
        for (uint256 i = 0; i < retired.length; i++) {
            out[i] = RetiredContract(retired[i].contractName, lazy(retired[i].template));
        }
        return out;
    }

    function lazy(EncodableDeploySuite memory suite) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: suite.suite,
            creationCode: LibLazyBytes.inlined(suite.creationCode),
            storedDeployedAddress: suite.storedDeployedAddress,
            storedBytecodeHash: suite.storedBytecodeHash,
            storedRuntimeCode: LibLazyBytes.inlined(suite.storedRuntimeCode),
            artifactPath: suite.artifactPath,
            dependencies: LibLazyBytes.inlined(suite.dependencies),
            mechanismData: LibLazyBytes.inlined(suite.mechanismData),
            networks: suite.networks,
            describedByMeta: LibLazyBytes.inlined(suite.describedByMeta)
        });
    }

    function encodable(ExternalDeployment[] memory externals)
        internal
        view
        returns (EncodableExternalDeployment[] memory)
    {
        EncodableExternalDeployment[] memory out = new EncodableExternalDeployment[](externals.length);
        for (uint256 i = 0; i < externals.length; i++) {
            out[i] = EncodableExternalDeployment(
                externals[i].deployedAddress, externals[i].codeHash, externals[i].runtimeCode.get()
            );
        }
        return out;
    }

    function lazy(EncodableExternalDeployment[] memory externals) internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory out = new ExternalDeployment[](externals.length);
        for (uint256 i = 0; i < externals.length; i++) {
            out[i] = ExternalDeployment(
                externals[i].deployedAddress, externals[i].codeHash, LibLazyBytes.inlined(externals[i].runtimeCode)
            );
        }
        return out;
    }

    function lazy(EncodableDeploySuite[] memory suites) internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory out = new DeploySuite[](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            out[i] = lazy(suites[i]);
        }
        return out;
    }
}
