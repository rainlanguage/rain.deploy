// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibMockCreate2Mechanism} from "../lib/LibMockCreate2Mechanism.sol";
import {MockBoundOwner} from "./MockBoundOwner.sol";
import {MockCreate2Deploy} from "./MockCreate2Deploy.sol";

/// @dev The key of the suite `PerNetworkOwnerDeploy` binds to each network's owner.
string constant OWNER_BOUND_SUITE = "owner-bound";

/// @title PerNetworkOwnerDeploy
/// @notice `MockCreate2Deploy` overriding `deployStepData` and `deployedAddress` so `OWNER_BOUND_SUITE` deploys
/// `MockBoundOwner` bound to the owner set for each chain id, at that network's salt, whatever creation code the
/// suite carries.
contract PerNetworkOwnerDeploy is MockCreate2Deploy {
    mapping(uint256 => address) internal sOwners;

    function setOwner(uint256 chainId, address owner) external {
        sOwners[chainId] = owner;
    }

    function isOwnerBound(DeploySuite memory suite) internal pure returns (bool) {
        return keccak256(bytes(suite.suite)) == keccak256(bytes(OWNER_BOUND_SUITE));
    }

    function ownerBoundCreationCode(uint256 chainId) internal view returns (bytes memory) {
        return abi.encodePacked(type(MockBoundOwner).creationCode, abi.encode(sOwners[chainId]));
    }

    function deployStepData(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes memory)
    {
        if (!isOwnerBound(suite)) {
            return super.deployStepData(d, suite, chainId);
        }
        return abi.encode(
            LibMockCreate2Mechanism.decode(suite).factory,
            LibMockCreate2Mechanism.salt(suite, chainId),
            ownerBoundCreationCode(chainId)
        );
    }

    function deployedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (address)
    {
        if (!isOwnerBound(suite)) {
            return super.deployedAddress(d, suite, chainId);
        }
        return LibMockCreate2Mechanism.create2Address(
            LibMockCreate2Mechanism.decode(suite).factory,
            LibMockCreate2Mechanism.salt(suite, chainId),
            ownerBoundCreationCode(chainId)
        );
    }
}
