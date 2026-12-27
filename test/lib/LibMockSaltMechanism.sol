// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibExtrospectBytecode} from "rain-extrospection-0.1.33/src/lib/LibExtrospectBytecode.sol";
import {
    DeployDeclaration,
    DeployMechanismHandler,
    DeploySuite,
    SnapshotFile
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "../../src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeploySnapshot} from "../../src/lib/LibRainDeploySnapshot.sol";
import {LibMockCreate2Mechanism, MOCK_CREATE2_FACTORY} from "./LibMockCreate2Mechanism.sol";
import {LibMockMechanismProbe} from "./LibMockMechanismProbe.sol";
import {MockCreate2Factory} from "../concrete/MockCreate2Factory.sol";

bytes32 constant MOCK_SALT_MECHANISM_ID = keccak256("rain.deploy.mock.salt.mechanism");

/// @title LibMockSaltMechanism
/// @notice A second test-only mechanism: CREATE2 through `MockCreate2Factory` at `MOCK_CREATE2_FACTORY`, one address
/// on every network, its `mechanismData` its id and the salt, abi-encoded.
library LibMockSaltMechanism {
    event MockSaltVerification(string suite, address deployed);

    function handler() internal pure returns (DeployMechanismHandler memory) {
        return DeployMechanismHandler({
            id: MOCK_SALT_MECHANISM_ID,
            config: "",
            deployedAddress: deployedAddress,
            recordedAddress: recordedAddress,
            deployStepData: deployStepData,
            references: references,
            deployStep: deployStep,
            deployStepLocally: deployStepLocally,
            deployLocally: deployLocally,
            deployLocallyOnChain: deployLocallyOnChain,
            placeForDeployStep: placeForDeployStep,
            addRecordedNetworks: addRecordedNetworks,
            checkNetworkFrozen: checkNetworkFrozen,
            checkOnChain: checkOnChain,
            checkBroadcastSeat: checkBroadcastSeat,
            checkDeclaration: checkDeclaration,
            checkNetwork: checkNetwork,
            logVerification: logVerification,
            writeSuiteSnapshot: writeSuiteSnapshot,
            releasedMechanismData: releasedMechanismData,
            releasedImport: releasedImport,
            legacyRecordId: legacyRecordId,
            checkNetworks: checkNetworks
        });
    }

    /// Appends the mock salt handler to `d`.
    /// @param d The declaration, mutated.
    function extend(DeployDeclaration memory d) internal pure {
        LibRainDeployDeclaration.addMechanism(d, handler());
    }

    function encode(bytes32 create2Salt) internal pure returns (bytes memory) {
        return abi.encode(MOCK_SALT_MECHANISM_ID, create2Salt);
    }

    function salt(DeploySuite memory suite) internal view returns (bytes32) {
        (, bytes32 create2Salt) = abi.decode(suite.mechanismData.get(), (bytes32, bytes32));
        return create2Salt;
    }

    function deployedAddress(DeployDeclaration memory, DeploySuite memory suite, uint256)
        internal
        view
        returns (address)
    {
        return LibMockCreate2Mechanism.create2Address(MOCK_CREATE2_FACTORY, salt(suite), suite.creationCode.get());
    }

    function recordedAddress(DeployDeclaration memory, DeploySuite memory suite, uint256)
        internal
        pure
        returns (bool, address)
    {
        // forge-lint: disable-next-line(boolean-cst)
        return (true, suite.storedDeployedAddress);
    }

    function deployStepData(DeployDeclaration memory, DeploySuite memory suite, uint256)
        internal
        view
        returns (bytes memory)
    {
        return abi.encode(MOCK_CREATE2_FACTORY, salt(suite), suite.creationCode.get());
    }

    /// @return Per chain id: the constants reachable in its creation code, then its factory.
    function references(DeployDeclaration memory, DeploySuite memory suite, uint256[] memory chainIds)
        internal
        view
        returns (uint256[][] memory)
    {
        uint256[] memory factory = new uint256[](1);
        factory[0] = uint256(uint160(MOCK_CREATE2_FACTORY));
        uint256[] memory values = LibRainDeployDeclaration.concatValues(
            LibExtrospectBytecode.scanConstantsReachableInBytecode(suite.creationCode.get()), factory
        );
        uint256[][] memory perChain = new uint256[][](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            perChain[i] = values;
        }
        return perChain;
    }

    function deployStep(DeployDeclaration memory, DeploySuite memory)
        internal
        pure
        returns (function(Vm, string memory, address, bytes memory) internal returns (address))
    {
        return LibMockCreate2Mechanism.create2DeployStep;
    }

    function deployStepLocally(DeployDeclaration memory, DeploySuite memory)
        internal
        pure
        returns (function(Vm, address, bytes memory) internal returns (address))
    {
        return LibMockCreate2Mechanism.create2DeployStepLocally;
    }

    /// @return Its one address.
    function deployLocally(LocalDeployContext memory ctx, DeploySuite memory suite) internal returns (address) {
        address[] memory own = new address[](1);
        own[0] = deployedAddress(ctx.d, suite, 0);
        LibRainDeployDeclaration.etchDependencyClosure(ctx, suite, own);
        ctx.vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
        return MockCreate2Factory(MOCK_CREATE2_FACTORY).deploy(salt(suite), suite.creationCode.get());
    }

    function deployLocallyOnChain(LocalDeployContext memory ctx, DeploySuite memory suite) internal {
        deployLocally(ctx, suite);
    }

    /// Etches the factory the CREATE2 mock's local deploy step, which this mechanism runs, deploys through.
    function placeForDeployStep(LocalDeployContext memory ctx, DeploySuite memory, uint256) internal {
        ctx.vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
    }

    function addRecordedNetworks(DeployDeclaration memory, DeploySuite memory suite) internal view {
        LibMockMechanismProbe.addRecordedNetworks(MOCK_SALT_MECHANISM_ID, suite.suite);
    }

    function checkNetworkFrozen(DeployDeclaration memory, DeploySuite memory, string memory, uint256, address)
        internal
        pure {}

    function checkOnChain(
        DeployDeclaration memory,
        DeploySuite memory suite,
        string memory network,
        uint256 chainId,
        address deployed
    ) internal view {
        LibMockMechanismProbe.checkOnChain(MOCK_SALT_MECHANISM_ID, suite.suite, network, chainId, deployed);
    }

    function checkBroadcastSeat(DeployDeclaration memory, DeploySuite memory, uint256, address) internal pure {}

    function checkDeclaration(DeployDeclaration memory) internal view {
        LibMockMechanismProbe.checkDeclaration(MOCK_SALT_MECHANISM_ID);
    }

    /// Reports its config as `d` declares it, so a test pins that the hook reads the caller's declaration.
    function checkNetwork(DeployDeclaration memory d, string memory onNetwork, uint256 chainId) internal view {
        LibMockMechanismProbe.checkNetwork(MOCK_SALT_MECHANISM_ID, onNetwork, chainId);
        LibMockMechanismProbe.declaredConfig(
            MOCK_SALT_MECHANISM_ID,
            d.mechanisms[LibRainDeployDeclaration.mechanismIndexById(d, MOCK_SALT_MECHANISM_ID, onNetwork)].config
        );
    }

    function logVerification(
        DeployDeclaration memory,
        Vm,
        string[] memory,
        DeploySuite memory suite,
        address[] memory deployed
    ) internal {
        emit MockSaltVerification(suite.suite, deployed[0]);
    }

    function writeSuiteSnapshot(
        DeployDeclaration memory,
        DeploySuiteIndex memory,
        Vm vm,
        SnapshotFile memory file,
        DeploySuite memory suite
    ) internal returns (string memory) {
        string memory path = LibRainDeploySnapshot.writeSnapshot(
            vm,
            file.root,
            file.dir,
            file.contractName,
            file.spdxLicenseIdentifier,
            file.copyrightText,
            suite.creationCode.get(),
            suite.dependencies.get()
        );
        vm.writeLine(
            path,
            string.concat(
                "bytes constant MECHANISM_DATA = hex\"",
                vm.replace(vm.toString(suite.mechanismData.get()), "0x", ""),
                "\";"
            )
        );
        return path;
    }

    function releasedMechanismData(DeployDeclaration memory, Vm, string memory, bool, string memory prefix)
        internal
        pure
        returns (string memory)
    {
        return string.concat(prefix, "_MECHANISM_DATA");
    }

    function releasedImport(DeployDeclaration memory, string memory root) internal pure returns (string memory) {
        return string.concat("import {LibMockSaltMechanism} from \"", root, "../test/lib/LibMockSaltMechanism.sol\";\n");
    }

    function legacyRecordId(DeployDeclaration memory, Vm, string memory path) internal view returns (bytes32) {
        return LibMockMechanismProbe.legacyRecordId(MOCK_SALT_MECHANISM_ID, path);
    }

    function checkNetworks(DeployDeclaration memory, SupportedNetwork[] memory networks)
        internal
        view
        returns (uint256[] memory)
    {
        return LibMockMechanismProbe.checkNetworks(MOCK_SALT_MECHANISM_ID, LibRainDeploy.networkChainIds(networks));
    }
}
