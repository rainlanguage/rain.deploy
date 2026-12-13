// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {StdConstants} from "forge-std-1.17.0/src/StdConstants.sol";
import {NetworkDependency, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {MockNetworkDeploy} from "../lib/LibMockNetworkRecord.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../lib/LibMockCreate2Mechanism.sol";
import {MockImmutableBeaconBound} from "../concrete/MockImmutableBeaconBound.sol";
import {MockCreate2DeploySuites} from "./MockCreate2DeploySuites.sol";

/// @dev The key of the suite whose deploy step data and runtime code differ per chain.
string constant PER_CHAIN_CODE_SUITE = "per-chain-code";

/// @title PerChainCodeDeploySuites
/// @notice `PER_CHAIN_CODE_SUITE`: `MockImmutableBeaconBound` bound to each chain's beacon, at that chain's mock salt,
/// with each chain's expected code hash set from outside. A harness overrides `deployStepData`, `deployedAddress` and
/// `expectedBytecodeHash` with the `perChain*` functions for that suite.
abstract contract PerChainCodeDeploySuites is MockCreate2DeploySuites {
    mapping(uint256 => address) internal sBeacons;
    mapping(uint256 => bytes32) internal sExpectedBytecodeHashes;
    /// Nonzero where `deployedAddress` answers other than where the chain's data lands.
    mapping(uint256 => address) internal sMisdeclaredAddresses;
    /// Where `deployedAddress` answers `address(0)`.
    mapping(uint256 => bool) internal sUndeployed;
    /// Among the suite's `networks` but recorded nothing on by its mechanism.
    mapping(uint256 => bool) internal sUnrecorded;

    function setBeacon(uint256 chainId, address beacon) external {
        sBeacons[chainId] = beacon;
    }

    function setExpectedBytecodeHash(uint256 chainId, bytes32 expected) external {
        sExpectedBytecodeHashes[chainId] = expected;
    }

    function setMisdeclaredAddress(uint256 chainId, address misdeclared) external {
        sMisdeclaredAddresses[chainId] = misdeclared;
    }

    function setUndeployed(uint256 chainId) external {
        sUndeployed[chainId] = true;
    }

    function setUnrecorded(uint256 chainId) external {
        sUnrecorded[chainId] = true;
    }

    function perChainBeacon(uint256 chainId) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encode("rain.deploy.per-chain-code.beacon", chainId)))));
    }

    /// Binds each of `perChainCodeChainIds()` to its own beacon, expecting the code `MockImmutableBeaconBound` has
    /// when `new` deploys it with that beacon.
    function bindPerChainCode() external {
        uint256[] memory chainIds = perChainCodeChainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            address beacon = perChainBeacon(chainIds[i]);
            sBeacons[chainIds[i]] = beacon;
            sExpectedBytecodeHashes[chainIds[i]] = address(new MockImmutableBeaconBound(beacon)).codehash;
        }
    }

    function isPerChainCode(DeploySuite memory suite) internal pure returns (bool) {
        return keccak256(bytes(suite.suite)) == keccak256(bytes(PER_CHAIN_CODE_SUITE));
    }

    function perChainCreationCode(uint256 chainId) internal view returns (bytes memory) {
        return abi.encodePacked(type(MockImmutableBeaconBound).creationCode, abi.encode(sBeacons[chainId]));
    }

    function perChainDeployStepData(DeploySuite memory suite, uint256 chainId) internal view returns (bytes memory) {
        return
            abi.encode(
                MOCK_CREATE2_FACTORY, LibMockCreate2Mechanism.salt(suite, chainId), perChainCreationCode(chainId)
            );
    }

    function perChainLandingAddress(DeploySuite memory suite, uint256 chainId) internal view returns (address) {
        return LibMockCreate2Mechanism.create2Address(
            MOCK_CREATE2_FACTORY, LibMockCreate2Mechanism.salt(suite, chainId), perChainCreationCode(chainId)
        );
    }

    function perChainDeployedAddress(DeploySuite memory suite, uint256 chainId) internal view returns (address) {
        if (sUndeployed[chainId]) {
            return address(0);
        }
        address misdeclared = sMisdeclaredAddresses[chainId];
        return misdeclared == address(0) ? perChainLandingAddress(suite, chainId) : misdeclared;
    }

    function perChainExpectedBytecodeHash(uint256 chainId) internal view returns (bytes32) {
        return sExpectedBytecodeHashes[chainId];
    }

    /// `PER_CHAIN_CODE_SUITE` on each of `chainIds`, recording where each chain's data lands except on chains set
    /// unrecorded. Its stored code is the artifact's, with a zero beacon no chain's data deploys.
    function perChainCodeSuite(uint256[] memory chainIds) internal view returns (DeploySuite memory) {
        string memory artifactPath = "test/concrete/MockImmutableBeaconBound.sol:MockImmutableBeaconBound";
        bytes memory storedRuntimeCode = StdConstants.VM.getDeployedCode(artifactPath);
        string[] memory names = new string[](chainIds.length);
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](chainIds.length);
        uint256 recorded = 0;
        for (uint256 i = 0; i < chainIds.length; i++) {
            names[i] = LibMockCreate2Mechanism.networkName(chainIds[i]);
            if (sUnrecorded[chainIds[i]]) {
                continue;
            }
            bytes memory data = abi.encode(chainIds[i]);
            networks[recorded++] = MockNetworkDeploy({
                chainId: chainIds[i],
                data: data,
                deployedAddress: LibMockCreate2Mechanism.create2Address(
                    MOCK_CREATE2_FACTORY,
                    LibMockCreate2Mechanism.networkSalt(MOCK_CREATE2_SALT, data),
                    perChainCreationCode(chainIds[i])
                )
            });
        }
        assembly ("memory-safe") {
            mstore(networks, recorded)
        }
        return DeploySuite({
            networks: names,
            suite: PER_CHAIN_CODE_SUITE,
            creationCode: LibLazyBytes.inlined(type(MockImmutableBeaconBound).creationCode),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(storedRuntimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(storedRuntimeCode),
            artifactPath: artifactPath,
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(
                LibMockCreate2Mechanism.encode(
                    MockCreate2Mechanism({
                        factory: MOCK_CREATE2_FACTORY,
                        salt: MOCK_CREATE2_SALT,
                        perNetwork: true,
                        networks: networks,
                        root: sMockRecordRoot
                    })
                )
            ),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// Arbitrum One, Polygon and Base.
    function perChainCodeChainIds() internal pure returns (uint256[] memory) {
        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 42161;
        chainIds[1] = 137;
        chainIds[2] = 8453;
        return chainIds;
    }

    /// The aliases of `perChainCodeChainIds()`, in order.
    function perChainCodeNetworks() internal pure returns (string[] memory) {
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        names[2] = LibRainDeploy.BASE;
        return names;
    }
}
