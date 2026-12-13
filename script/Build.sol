// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {BuildScript, GeneratedContract, RetiredContract} from "../src/abstract/BuildScript.sol";
import {DeployDeclaration, DeploySuite, NetworkDependency} from "../src/abstract/RainDeploySuitesBase.sol";
import {ParameterisedContract, RegistryDeploySuites} from "../src/abstract/RegistryDeploySuites.sol";
import {LibRainDeploySnapshot} from "../src/lib/LibRainDeploySnapshot.sol";
import {LibRainDeployZoltuMechanism} from "../src/lib/LibRainDeployZoltuMechanism.sol";
import {LibLazyBytes} from "../src/lib/LibLazyBytes.sol";

/// @title Build
/// @notice Generates the deterministic-deploy pins for every contract this repo
/// deploys. `run()`, `cutRelease()` and every generated lib are inherited from
/// `BuildScript`.
///
/// Alias libs point at each contract's newest frozen `<tag>/` release, so
/// `LibConfigRegistry` and `LibMigrationRegistry` resolve against what is
/// deployed. `candidate/` is build output only: nothing deploys or aliases it.
/// The frozen `<tag>/` directories are what
/// `RegistryDeploySuites.releasedSuites()` enumerates.
///
/// `parameterisedContracts()` adds only rolling snapshots: see its
/// declaration.
contract Build is BuildScript, RegistryDeploySuites {
    /// @inheritdoc BuildScript
    function generatedContracts(DeployDeclaration memory) internal pure override returns (GeneratedContract[] memory) {
        GeneratedContract[] memory contracts = new GeneratedContract[](3);
        contracts[0] = GeneratedContract({
            contractName: "ConfigRegistry",
            constantPrefix: "CONFIG_REGISTRY",
            suite: "config-registry",
            artifactPath: "src/concrete/ConfigRegistry.sol:ConfigRegistry",
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            unanchorableReason: ""
        });
        contracts[1] = GeneratedContract({
            contractName: "MigrationRegistry",
            constantPrefix: "MIGRATION_REGISTRY",
            suite: "migration-registry",
            artifactPath: "src/concrete/MigrationRegistry.sol:MigrationRegistry",
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            unanchorableReason: ""
        });
        contracts[2] = GeneratedContract({
            contractName: "PreStateChecker",
            constantPrefix: "PRE_STATE_CHECKER",
            suite: "pre-state-checker",
            artifactPath: "src/concrete/PreStateChecker.sol:PreStateChecker",
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            unanchorableReason: ""
        });
        return contracts;
    }

    /// @inheritdoc BuildScript
    /// @dev The artifact path names a source this repo no longer has: a frozen
    /// release is checked against its recorded bytecode, and its source is
    /// verified from the tag it was cut at.
    function retiredContracts() internal pure override returns (RetiredContract[] memory) {
        RetiredContract[] memory retired = new RetiredContract[](1);
        retired[0] = RetiredContract({
            contractName: "AddressRegistry",
            template: DeploySuite({
                networks: new string[](0),
                describedByMeta: LibLazyBytes.empty(),
                suite: ADDRESS_REGISTRY_SUITE,
                creationCode: LibLazyBytes.empty(),
                storedDeployedAddress: address(0),
                storedBytecodeHash: bytes32(0),
                storedRuntimeCode: LibLazyBytes.empty(),
                artifactPath: "src/concrete/AddressRegistry.sol:AddressRegistry",
                dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
                mechanismData: LibLazyBytes.empty()
            })
        });
        return retired;
    }

    /// @inheritdoc BuildScript
    /// @dev The deploy suites, then each parameterised contract's snapshot under
    /// the name `regenerateSnapshots` writes it as: the artifact's contract name.
    function releaseRecordNames(DeployDeclaration memory, GeneratedContract[] memory generated)
        internal
        pure
        override
        returns (string[] memory)
    {
        string[] memory suites = snapshotContractNames(generated);
        ParameterisedContract[] memory parameterised = parameterisedContracts();
        string[] memory names = new string[](suites.length + parameterised.length);
        for (uint256 i = 0; i < suites.length; i++) {
            names[i] = suites[i];
        }
        for (uint256 i = 0; i < parameterised.length; i++) {
            names[suites.length + i] = parameterisedContractName(parameterised[i]);
        }
        return names;
    }

    /// @inheritdoc BuildScript
    function regenerateSnapshots() internal override {
        GeneratedContract[] memory contracts = checkedGeneratedContracts(declaration());
        for (uint256 i = 0; i < contracts.length; i++) {
            LibRainDeploySnapshot.writeSnapshot(
                vm,
                recordRoot(),
                LibRainDeploySnapshot.CANDIDATE,
                contracts[i].contractName,
                vm.getCode(contracts[i].artifactPath),
                contracts[i].dependencies
            );
        }

        ParameterisedContract[] memory parameterised = parameterisedContracts();
        for (uint256 i = 0; i < parameterised.length; i++) {
            LibRainDeploySnapshot.writeParameterisedSnapshot(
                vm,
                recordRoot(),
                LibRainDeploySnapshot.CANDIDATE,
                parameterisedContractName(parameterised[i]),
                parameterised[i].spdxLicenseIdentifier,
                parameterised[i].copyrightText,
                vm.getCode(parameterised[i].artifactPath),
                parameterised[i].referenceConstructorArgs
            );
        }
    }
}
