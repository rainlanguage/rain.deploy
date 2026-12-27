// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase,
    SnapshotFile
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeploySnapshot} from "../../src/lib/LibRainDeploySnapshot.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";

/// @title ExternalDeploySuites
/// @notice Every reader of the declaration, exposed externally so a plain
/// `Test` contract can drive them and `vm.expectRevert` lands at the right call
/// depth.
///
/// Here rather than on each fixture because every fixture needs all of them,
/// and a declaration that is refused has to be refused on ALL of them — a
/// wrapper a fixture forgot to carry is a reader nothing checks that fixture
/// through.
abstract contract ExternalDeploySuites is RainDeploySuitesBase {
    function externalReleased() external view returns (EncodableDeploySuite[] memory) {
        return LibEncodableDeploySuite.encodable(declaration().released);
    }

    /// @return The id of each of the declaration's mechanisms, in order.
    function externalMechanismIds() external view returns (bytes32[] memory) {
        DeployDeclaration memory d = declaration();
        bytes32[] memory ids = new bytes32[](d.mechanisms.length);
        for (uint256 i = 0; i < ids.length; i++) {
            ids[i] = d.mechanisms[i].id;
        }
        return ids;
    }

    function externalAllSuites() external view returns (EncodableDeploySuite[] memory) {
        return LibEncodableDeploySuite.encodable(allSuites(declaration()));
    }

    function externalSuiteByName(string memory requested) external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(suiteByName(declaration(), requested));
    }

    function externalSuiteIndex(string memory requested) external view returns (uint256) {
        return suiteIndex(allSuites(declaration()), requested);
    }

    function externalSuiteIndexIn(EncodableDeploySuite[] memory suites, string memory requested)
        external
        pure
        returns (uint256)
    {
        return suiteIndex(LibEncodableDeploySuite.lazy(suites), requested);
    }

    function externalSuiteNames() external view returns (string memory) {
        return suiteNames(declaration());
    }

    function externalNetworks() external view returns (string[] memory) {
        return declaration().networks;
    }

    function externalCheckSuiteKey(uint256 index, string memory suite) external pure {
        checkSuiteKey(index, suite);
    }

    /// @return The id of the mechanism `mechanismIndexOf` resolves for `suite`.
    function externalMechanismOf(EncodableDeploySuite memory encodedSuite) external view returns (bytes32) {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declaration();
        return d.mechanisms[mechanismIndexOf(d, suite)].id;
    }

    function externalDeployedAddress(EncodableDeploySuite memory encodedSuite, uint256 chainId)
        external
        view
        returns (address)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployedAddress(declaration(), suite, chainId);
    }

    function externalDeployedAddresses(EncodableDeploySuite memory encodedSuite)
        external
        view
        returns (address[] memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployedAddresses(declaration(), suite);
    }

    function externalRecordedAddress(EncodableDeploySuite memory encodedSuite, uint256 chainId)
        external
        view
        returns (address)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return recordedAddress(declaration(), suite, chainId);
    }

    function externalRecordedAddresses(EncodableDeploySuite memory encodedSuite)
        external
        view
        returns (bool[] memory, address[] memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return recordedAddresses(declaration(), suite);
    }

    function externalDeployStepData(EncodableDeploySuite memory encodedSuite, uint256 chainId)
        external
        view
        returns (bytes memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployStepData(declaration(), suite, chainId);
    }

    function externalRunDeployStep(
        Vm stepVm,
        EncodableDeploySuite memory encodedSuite,
        string memory network,
        address deployer,
        bytes memory data
    ) external returns (address) {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployStep(declaration(), suite)(stepVm, network, deployer, data);
    }

    function externalDeployLocally(Vm localVm, EncodableDeploySuite memory encodedSuite, string memory network)
        external
        returns (address)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployLocally(
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: localVm, network: network
            }),
            suite
        );
    }

    function externalDeployStepDataLocally(
        Vm localVm,
        EncodableDeploySuite memory encodedSuite,
        string memory network,
        uint256 chainId
    ) external returns (address) {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployStepDataLocally(
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: localVm, network: network
            }),
            suite,
            chainId,
            address(this)
        );
    }

    function externalDeployLocallyOnChain(Vm localVm, EncodableDeploySuite memory encodedSuite, string memory network)
        external
    {
        DeploySuite memory suite = encodedSuite.lazy();
        deployLocallyOnChain(
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: localVm, network: network
            }),
            suite
        );
    }

    /// @return `suite` as `addRecordedNetworks` leaves it.
    function externalAddRecordedNetworks(EncodableDeploySuite memory encodedSuite)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        addRecordedNetworks(declaration(), suite);
        return LibEncodableDeploySuite.encodable(suite);
    }

    function externalCheckNetworkFrozen(
        EncodableDeploySuite memory encodedFrozen,
        string memory network,
        uint256 chainId,
        address where
    ) external view {
        DeploySuite memory frozen = encodedFrozen.lazy();
        checkNetworkFrozen(declaration(), frozen, network, chainId, where);
    }

    function externalCheckNetworksFrozen(
        EncodableDeploySuite memory encodedFrozen,
        EncodableDeploySuite memory encodedOnNetworks,
        string[] memory networks
    ) external view {
        DeploySuite memory frozen = encodedFrozen.lazy();
        DeploySuite memory onNetworks = encodedOnNetworks.lazy();
        checkNetworksFrozen(declaration(), frozen, onNetworks, networks);
    }

    function externalCheckOnChain(
        EncodableDeploySuite memory encodedSuite,
        string memory network,
        uint256 chainId,
        address deployed
    ) external {
        DeploySuite memory suite = encodedSuite.lazy();
        checkOnChain(declaration(), suite, network, chainId, deployed);
    }

    function externalLogVerification(
        Vm logVm,
        string[] memory networks,
        EncodableDeploySuite memory encodedSuite,
        address[] memory deployed
    ) external {
        DeploySuite memory suite = encodedSuite.lazy();
        logVerification(declaration(), logVm, networks, suite, deployed);
    }

    function externalWriteSuiteSnapshot(
        Vm fileVm,
        string memory root,
        string memory dir,
        string memory contractName,
        string memory spdxLicenseIdentifier,
        string memory copyrightText,
        EncodableDeploySuite memory encodedSuite
    ) external returns (string memory) {
        DeploySuite memory suite = encodedSuite.lazy();
        return writeSuiteSnapshot(
            declaration(),
            LibRainDeployDeclaration.emptyIndex(),
            fileVm,
            SnapshotFile(root, dir, contractName, spdxLicenseIdentifier, copyrightText),
            suite
        );
    }

    /// @return The released-lib expression of the record at `path`, by the mechanism its record declares.
    function externalReleasedMechanismData(Vm fileVm, string memory path, string memory prefix)
        external
        view
        returns (string memory)
    {
        DeployDeclaration memory d = declaration();
        (bool mechanismData,) = LibRainDeploySnapshot.recordedMechanismShape(fileVm, path);
        uint256 mechanism = LibRainDeployDeclaration.mechanismIndexById(
            d, LibRainDeploySnapshot.recordedMechanismId(d, fileVm, path), path
        );
        return d.mechanisms[mechanism].releasedMechanismData(d, fileVm, path, mechanismData, prefix);
    }
}
