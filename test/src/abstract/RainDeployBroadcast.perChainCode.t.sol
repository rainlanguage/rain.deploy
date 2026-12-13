// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeploySuite, NoExpectedBytecodeHash} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {MOCK_CREATE2_FACTORY} from "../../lib/LibMockCreate2Mechanism.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockCreate2Factory} from "../../concrete/MockCreate2Factory.sol";
import {MockImmutableBeaconBound} from "../../concrete/MockImmutableBeaconBound.sol";
import {PerChainCodeDeploy} from "../../concrete/PerChainCodeDeploy.sol";
import {PER_CHAIN_CODE_SUITE} from "../../abstract/PerChainCodeDeploySuites.sol";

/// @title RainDeployBroadcastPerChainCodeTest
/// @notice One broadcast run of a suite whose runtime code differs per chain holds each network to that chain's own
/// expected code hash.
contract RainDeployBroadcastPerChainCodeTest is Test {
    PerChainCodeDeploy internal sDeploy;
    LocalForkVm internal sForkVm;

    function setUp() external {
        sDeploy = new PerChainCodeDeploy();
        sForkVm = new LocalForkVm();
        vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
        sDeploy.bindPerChainCode();
    }

    /// The runtime code `new` leaves for `chainId`'s beacon.
    function newCode(uint256 chainId) internal returns (bytes memory) {
        return address(new MockImmutableBeaconBound(sDeploy.externalPerChainBeacon(chainId))).code;
    }

    function broadcast() external returns (address[] memory) {
        DeploySuite memory suite = LibEncodableDeploySuite.lazy(sDeploy.externalPerChainCodeSuite());
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)), sDeploy.externalPerChainCodeNetworks(), 1, LibEncodableDeploySuite.encodable(suite)
        );
        return deployed;
    }

    /// Each network gets its own chain's code at its own address, none of which is another's.
    function testOneRunDeploysEachChainsOwnCode() external {
        uint256[] memory chainIds = sDeploy.externalPerChainCodeChainIds();
        address[] memory deployed = this.broadcast();

        assertEq(deployed.length, chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(deployed[i], sDeploy.externalPerChainLandingAddress(chainIds[i]));
            assertEq(deployed[i].code, newCode(chainIds[i]));
            assertEq(MockImmutableBeaconBound(deployed[i]).iBeacon(), sDeploy.externalPerChainBeacon(chainIds[i]));
            for (uint256 j = 0; j < i; j++) {
                assertNotEq(deployed[i].codehash, deployed[j].codehash);
            }
        }
    }

    /// A network expecting another chain's code is refused once its own code lands, naming both.
    /// @param a The network expecting the other chain's code.
    /// @param b The chain whose code it expects.
    function testRefusesANetworkExpectingAnotherChainsCode(uint256 a, uint256 b) external {
        uint256[] memory chainIds = sDeploy.externalPerChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        b = bound(b, 0, chainIds.length - 1);
        vm.assume(a != b);
        bytes32 other = keccak256(newCode(chainIds[b]));
        sDeploy.setExpectedBytecodeHash(chainIds[a], other);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                sDeploy.externalPerChainCodeNetworks()[a],
                sDeploy.externalPerChainLandingAddress(chainIds[a]),
                other,
                keccak256(newCode(chainIds[a]))
            )
        );
        this.broadcast();
    }

    /// A network with no expected code hash is refused rather than compared against zero.
    /// @param a The network with none.
    function testRefusesANetworkWithNoExpectedCodeHash(uint256 a) external {
        uint256[] memory chainIds = sDeploy.externalPerChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        sDeploy.setExpectedBytecodeHash(chainIds[a], bytes32(0));

        vm.expectRevert(abi.encodeWithSelector(NoExpectedBytecodeHash.selector, PER_CHAIN_CODE_SUITE, chainIds[a]));
        this.broadcast();
    }
}
