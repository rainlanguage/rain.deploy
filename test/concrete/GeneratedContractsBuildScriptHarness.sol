// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableRetiredContract} from "../../test/lib/LibEncodableDeploySuite.sol";
import {LibEncodableDeploySuite} from "../../test/lib/LibEncodableDeploySuite.sol";
import {BuildScript, GeneratedContract, RetiredContract} from "../../src/abstract/BuildScript.sol";
import {DeployDeclaration} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";

/// @title GeneratedContractsBuildScriptHarness
/// @notice A `BuildScript` whose generated and retired contracts are set by the
/// test, abi-encoded because storage cannot hold the memory arrays the hooks
/// return.
contract GeneratedContractsBuildScriptHarness is BuildScript {
    string internal sRoot;

    string internal sLibDir;

    bytes internal sGenerated;

    bytes internal sRetired;

    string[] internal sOwnPaths;

    /// @param root The record root, also the config root.
    /// @param libDirectory The directory the libs are written into.
    constructor(string memory root, string memory libDirectory) {
        sRoot = root;
        sLibDir = libDirectory;
        sGenerated = abi.encode(new GeneratedContract[](0));
        sRetired = abi.encode(new EncodableRetiredContract[](0));
    }

    /// @param generated `abi.encode` of what `generatedContracts` returns.
    /// @param retired `abi.encode` of what `retiredContracts` returns.
    function declare(bytes memory generated, bytes memory retired) external {
        sGenerated = generated;
        sRetired = retired;
    }

    /// @param paths What `buildGeneratedPaths` returns.
    function declareOwnPaths(string[] memory paths) external {
        sOwnPaths = paths;
    }

    function declaration() internal pure override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        return d;
    }

    /// @inheritdoc BuildScript
    function generatedContracts(DeployDeclaration memory) internal view override returns (GeneratedContract[] memory) {
        return abi.decode(sGenerated, (GeneratedContract[]));
    }

    /// @inheritdoc BuildScript
    function retiredContracts() internal view override returns (RetiredContract[] memory) {
        return LibEncodableDeploySuite.lazy(abi.decode(sRetired, (EncodableRetiredContract[])));
    }

    /// @inheritdoc BuildScript
    function regenerateSnapshots() internal override {}

    /// @inheritdoc BuildScript
    function buildGeneratedPaths() internal view override returns (string[] memory) {
        return sOwnPaths;
    }

    /// @inheritdoc BuildScript
    function recordRoot() internal view override returns (string memory) {
        return sRoot;
    }

    /// @inheritdoc BuildScript
    function configRoot() internal view override returns (string memory) {
        return sRoot;
    }

    /// @inheritdoc BuildScript
    function libDir() internal view override returns (string memory) {
        return sLibDir;
    }

    function externalSnapshotContractNames() external view returns (string[] memory) {
        return snapshotContractNames(checkedGeneratedContracts(declaration()));
    }

    function externalGeneratedPaths() external view returns (string[] memory) {
        DeployDeclaration memory d = declaration();
        return generatedPaths(d, checkedGeneratedContracts(d));
    }

    function externalRegenerateLibs() external {
        DeployDeclaration memory d = declaration();
        regenerateLibs(d, checkedGeneratedContracts(d));
    }
}
