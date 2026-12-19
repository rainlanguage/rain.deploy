// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibMockCreate2Mechanism} from "../lib/LibMockCreate2Mechanism.sol";
import {MockCreate2Deploy} from "./MockCreate2Deploy.sol";

/// @dev The key of the suite `PerNetworkBeaconDeploy` binds to each network's beacon.
string constant BEACON_BOUND_SUITE = "beacon-bound";

/// @title PerNetworkBeaconDeploy
/// @notice `MockCreate2Deploy` overriding `deployStepData` and `deployedAddress` so `BEACON_BOUND_SUITE` deploys its
/// creation code with the beacon set for each chain id appended, at that network's salt.
contract PerNetworkBeaconDeploy is MockCreate2Deploy {
    mapping(uint256 => address) internal sBeacons;

    function setBeacon(uint256 chainId, address beacon) external {
        sBeacons[chainId] = beacon;
    }

    function isBeaconBound(DeploySuite memory suite) internal pure returns (bool) {
        return keccak256(bytes(suite.suite)) == keccak256(bytes(BEACON_BOUND_SUITE));
    }

    function beaconBoundCreationCode(DeploySuite memory suite, uint256 chainId) internal view returns (bytes memory) {
        return abi.encodePacked(suite.creationCode.get(), abi.encode(sBeacons[chainId]));
    }

    function deployStepData(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes memory)
    {
        if (!isBeaconBound(suite)) {
            return super.deployStepData(d, suite, chainId);
        }
        return abi.encode(
            LibMockCreate2Mechanism.decode(suite).factory,
            LibMockCreate2Mechanism.salt(suite, chainId),
            beaconBoundCreationCode(suite, chainId)
        );
    }

    function deployedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (address)
    {
        if (!isBeaconBound(suite)) {
            return super.deployedAddress(d, suite, chainId);
        }
        return LibMockCreate2Mechanism.create2Address(
            LibMockCreate2Mechanism.decode(suite).factory,
            LibMockCreate2Mechanism.salt(suite, chainId),
            beaconBoundCreationCode(suite, chainId)
        );
    }
}
