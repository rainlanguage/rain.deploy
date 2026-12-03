// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "../../../src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExampleDeploySuites} from "../../abstract/ExampleDeploySuites.sol";

/// @title RainDeployVerifyChainNarrowNetworksTest
/// @notice The chain id check forks the networks the declaration names and no
/// others. It does not restore the fork it was on, so a run ends on the last
/// network it walked, and fork ids are handed out from zero, so an id of 1
/// existing means a network was forked that the declaration does not name.
contract RainDeployVerifyChainNarrowNetworksTest is ExampleDeploySuites, RainDeployVerifyChain {
    /// Base's chain id, as a fact of the world rather than a second read of the
    /// alias this contract declares.
    uint256 constant BASE_CHAIN_ID = 8453;

    /// @dev ONE network, and base rather than either end of the library's
    /// list, so a run that ignored the declaration ends on arbitrum or polygon.
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.BASE;
        LibRainDeployDeclaration.setNetworks(d, networks);
        LibRainDeployZoltuMechanism.extend(d);
        addExample(d);
        return d;
    }

    /// The chain id check reads the declared networks' `[etherscan]` entries
    /// and nothing else.
    function testChainIdBindingReadsOnlyTheDeclaredNetworks() external {
        assertLt(
            declaration().networks.length,
            LibRainDeploy.supportedNetworks().length,
            "this fixture declares every supported network, so a check that ignored it would read the same"
        );

        this.testSupportedNetworkChainIdsAreBound();

        assertEq(block.chainid, BASE_CHAIN_ID, "the check ended on a network the declaration does not name");

        (bool extraFork,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(1)));
        assertFalse(extraFork, "the check forked a network the declaration does not name");
    }

    /// An empty roster deploys nowhere, so the check refuses it rather than
    /// passing having forked nothing.
    function testEmptyRosterIsNoNetworks() external {
        vm.expectRevert(LibRainDeploy.NoNetworks.selector);
        this.checkNetworkChainIdsExternal(new string[](0));
    }

    /// External wrapper for `checkNetworkChainIds`.
    /// @param networks The network names.
    function checkNetworkChainIdsExternal(string[] memory networks) external {
        checkNetworkChainIds(LibRainDeploy.declaredNetworkConfigs(networks));
    }
}
