// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDependency, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {SuiteSeatsDeployKey} from "../../../src/abstract/RainDeployBroadcast.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {ConfigRegistry} from "../../../src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {ExampleDeployArbitrumNetworks} from "../../concrete/ExampleDeployArbitrumNetworks.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockRegistryResolvedOwner} from "../../concrete/MockRegistryResolvedOwner.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";
import {VALUE_TYPE} from "../../lib/ConfigTestBinding.sol";

/// @title RainDeployBroadcastSeatCheckOnForkStateTest
/// @notice The seat check runs a suite's constructor against each network's fork state.
contract RainDeployBroadcastSeatCheckOnForkStateTest is Test {
    address constant AUTHORITY = address(0xA11CE);
    address constant OTHER_OWNER = address(0xB0B);
    bytes32 constant NAME = keccak256("owner");
    uint256 constant DEPLOYER_KEY = 1;
    uint256 constant ARBITRUM_CHAIN_ID = 42161;
    uint256 constant BASE_CHAIN_ID = 8453;

    ExampleDeployArbitrumNetworks internal sDeploy;
    LocalForkVm internal sForkVm;
    address internal sRegistry;

    function setUp() external {
        sDeploy = new ExampleDeployArbitrumNetworks();
        sForkVm = new LocalForkVm();
        sRegistry = LibRainDeploy.etchAndDeployZoltu(vm, type(ConfigRegistry).creationCode);
    }

    /// A registry elsewhere holding `NAME` bound to `owner`, for a fork to copy onto the deployed registry.
    function registryBinding(address owner) internal returns (address) {
        IConfigRegistryV5 source = IConfigRegistryV5(address(new ConfigRegistry()));
        vm.prank(AUTHORITY);
        source.registerV5(AUTHORITY, NAME, VALUE_TYPE, abi.encode(owner), "");
        return address(source);
    }

    function resolvedOwnerSuite() internal view returns (DeploySuite memory) {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "registry-resolved-owner@0_0_1",
            abi.encodePacked(type(MockRegistryResolvedOwner).creationCode, abi.encode(AUTHORITY, NAME)),
            type(MockRegistryResolvedOwner).runtimeCode,
            "test/concrete/MockRegistryResolvedOwner.sol:MockRegistryResolvedOwner"
        );
        suite.networks = sDeploy.externalNetworks();
        DeployDependency[] memory declaredDependencies = new DeployDependency[](1);
        declaredDependencies[0] = DeployDependency({deployedAddress: sRegistry, codeHash: keccak256(sRegistry.code)});
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(declaredDependencies, suite.networks));
        return suite;
    }

    function arbitrum() internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return networks;
    }

    function arbitrumAndBase() internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.BASE;
        return networks;
    }

    /// The fork holds the binding the constructor resolves, so the seat check passes and the suite is broadcast.
    function testBroadcastResolvesABindingTheForkHolds() external {
        sForkVm.copyStorageOnSelect(ARBITRUM_CHAIN_ID, registryBinding(OTHER_OWNER), sRegistry);
        DeploySuite memory suite = resolvedOwnerSuite();

        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.startBroadcast.selector), 1);
        (address[] memory deployed,) = sDeploy.externalDeclareAndBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrum(), DEPLOYER_KEY
        );

        assertEq(deployed.length, 1);
        assertEq(deployed[0], suite.storedDeployedAddress);
        assertEq(MockRegistryResolvedOwner(deployed[0]).owner(), OTHER_OWNER);
    }

    /// A fork without the binding reverts the constructor, refusing the broadcast.
    function testBroadcastRefusesABindingTheForkLacks() external {
        DeploySuite memory suite = resolvedOwnerSuite();

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployFailed.selector, false, address(0)));
        sDeploy.externalDeclareAndBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrum(), DEPLOYER_KEY
        );
    }

    /// One network's fork binding the deploy key refuses the broadcast before any network is broadcast to, the
    /// first dispatched network seating someone else included.
    function testBroadcastRefusesAForkSeatingTheDeployKeyBeforeAnyBroadcast() external {
        sForkVm.copyStorageOnSelect(ARBITRUM_CHAIN_ID, registryBinding(OTHER_OWNER), sRegistry);
        sForkVm.copyStorageOnSelect(BASE_CHAIN_ID, registryBinding(vm.addr(DEPLOYER_KEY)), sRegistry);
        DeploySuite memory suite = resolvedOwnerSuite();

        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.startBroadcast.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(SuiteSeatsDeployKey.selector, suite.suite, suite.storedDeployedAddress));
        sDeploy.externalDeclareAndBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrumAndBase(), DEPLOYER_KEY
        );

        assertEq(suite.storedDeployedAddress.code.length, 0);
    }
}
