// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";

/// @title LibRainDeploySelectCheckedForkTest
/// @notice `selectCheckedFork` on local forks.
contract LibRainDeploySelectCheckedForkTest is Test {
    LocalForkVm internal sForkVm;

    function setUp() external {
        sForkVm = new LocalForkVm();
    }

    function externalSelectCheckedFork(
        SupportedNetwork memory network,
        uint256 forkId,
        NetworkDependency[] memory dependencies
    ) external {
        LibRainDeploy.selectCheckedFork(Vm(address(sForkVm)), network, forkId, dependencies);
    }

    function catalogued(string memory name) internal pure returns (SupportedNetwork memory) {
        string[] memory names = new string[](1);
        names[0] = name;
        return LibRainDeploy.declaredNetworkConfigs(names)[0];
    }

    function one(string memory network) internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = network;
        return networks;
    }

    function declaredDependencies(string memory network, address first, address second)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        NetworkDependency[] memory declared = new NetworkDependency[](2);
        declared[0] =
            NetworkDependency(one(network), DeployDependency({deployedAddress: first, codeHash: keccak256(hex"00")}));
        declared[1] =
            NetworkDependency(one(network), DeployDependency({deployedAddress: second, codeHash: keccak256(hex"01")}));
        return declared;
    }

    /// Dependencies declared on another network are not checked: absent and changed alike, the fork passes.
    function testIgnoresDependenciesDeclaredOnAnotherNetwork() external {
        vm.etch(address(0xabc), hex"02");
        this.externalSelectCheckedFork(
            catalogued(LibRainDeploy.POLYGON),
            137,
            declaredDependencies(LibRainDeploy.ARBITRUM_ONE, address(0xabc), address(0xdef))
        );
        assertEq(block.chainid, 137);
    }

    /// Of a list mixing networks, only the selected network's entries are checked: Arbitrum's absent entry is
    /// skipped on Polygon, and Polygon's absent entry is refused there.
    function testChecksOnlyTheSelectedNetworksEntries() external {
        NetworkDependency[] memory declared = new NetworkDependency[](2);
        declared[0] = NetworkDependency(
            one(LibRainDeploy.ARBITRUM_ONE),
            DeployDependency({deployedAddress: address(0xabc), codeHash: keccak256(hex"00")})
        );
        declared[1] = NetworkDependency(
            one(LibRainDeploy.POLYGON),
            DeployDependency({deployedAddress: address(0xdef), codeHash: keccak256(hex"01")})
        );
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.POLYGON, address(0xdef))
        );
        this.externalSelectCheckedFork(catalogued(LibRainDeploy.POLYGON), 137, declared);

        vm.etch(address(0xdef), hex"01");
        this.externalSelectCheckedFork(catalogued(LibRainDeploy.POLYGON), 137, declared);
    }

    /// The fork is selected before its chain id is checked, and stays selected.
    function testSelectsTheForkThenChecksItsChainId() external {
        assertTrue(block.chainid != 137);
        vm.expectCall(address(sForkVm), abi.encodeCall(LocalForkVm.selectFork, (137)), 1);
        this.externalSelectCheckedFork(catalogued(LibRainDeploy.POLYGON), 137, new NetworkDependency[](0));
        assertEq(block.chainid, 137);
    }

    /// A fork reporting another chain than the network's is refused naming both.
    function testRefusesAForkOfAnotherChain() external {
        sForkVm.setReportedChainId(1);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NetworkChainIdMismatch.selector, LibRainDeploy.ARBITRUM_ONE, 42161, 1)
        );
        this.externalSelectCheckedFork(catalogued(LibRainDeploy.ARBITRUM_ONE), 42161, new NetworkDependency[](0));
    }

    /// The chain id is checked before the dependencies.
    function testChecksTheChainIdBeforeTheDependencies() external {
        sForkVm.setReportedChainId(1);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NetworkChainIdMismatch.selector, LibRainDeploy.ARBITRUM_ONE, 42161, 1)
        );
        this.externalSelectCheckedFork(
            catalogued(LibRainDeploy.ARBITRUM_ONE),
            42161,
            declaredDependencies(LibRainDeploy.ARBITRUM_ONE, address(0xabc), address(0xdef))
        );
    }

    /// Every declared dependency is checked: one without code is refused naming the network and it.
    function testRefusesAMissingDependency() external {
        vm.etch(address(0xabc), hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.POLYGON, address(0xdef))
        );
        this.externalSelectCheckedFork(
            catalogued(LibRainDeploy.POLYGON),
            137,
            declaredDependencies(LibRainDeploy.POLYGON, address(0xabc), address(0xdef))
        );
    }

    /// A declared dependency holding other code is refused naming both code hashes.
    function testRefusesAChangedDependency() external {
        vm.etch(address(0xabc), hex"02");
        vm.etch(address(0xdef), hex"01");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.DependencyChanged.selector,
                LibRainDeploy.POLYGON,
                address(0xabc),
                keccak256(hex"00"),
                keccak256(hex"02")
            )
        );
        this.externalSelectCheckedFork(
            catalogued(LibRainDeploy.POLYGON),
            137,
            declaredDependencies(LibRainDeploy.POLYGON, address(0xabc), address(0xdef))
        );
    }

    /// The network's own fork with every declared dependency in place passes.
    function testAcceptsTheNetworksForkWithItsDependencies() external {
        vm.etch(address(0xabc), hex"00");
        vm.etch(address(0xdef), hex"01");
        this.externalSelectCheckedFork(
            catalogued(LibRainDeploy.POLYGON),
            137,
            declaredDependencies(LibRainDeploy.POLYGON, address(0xabc), address(0xdef))
        );
        assertEq(block.chainid, 137);
    }
}
