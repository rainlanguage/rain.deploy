// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "../../../src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExampleDeploySuites} from "../../abstract/ExampleDeploySuites.sol";
import {MockDeployableV2} from "../../concrete/MockDeployableV2.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_DEPLOYED_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "../../../src/generated/candidate/ConfigRegistry.sol";

/// @title RainDeployVerifyChainNotRequiredTest
/// @notice The chain group skips a suite on a network `requiresSuiteOn` does
/// not require it on, and only there. The second exemplar release is required
/// on base alone and live on every fork, so the inherited matrix passes;
/// absent everywhere, the matrix names base.
contract RainDeployVerifyChainNotRequiredTest is ExampleDeploySuites, RainDeployVerifyChain {
    /// The second suite's address.
    /// @return The address.
    function secondDeployedAddress() internal pure returns (address) {
        return LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode);
    }

    /// @dev The second release on base alone; everything else everywhere.
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        DeploySuite[] memory released = exampleReleased();
        released[1].networks = new string[](1);
        released[1].networks[0] = LibRainDeploy.BASE;
        LibRainDeployDeclaration.addReleased(d, released);
        LibRainDeployDeclaration.addCandidates(d, exampleCandidates());
        return d;
    }

    /// Both releases live on every fork.
    function setUp() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, CONFIG_REGISTRY_RUNTIME_CODE);
        vm.makePersistent(CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        vm.etch(secondDeployedAddress(), type(MockDeployableV2).runtimeCode);
        vm.makePersistent(secondDeployedAddress());
    }

    /// The fixture is only meaningful if base is not the first network walked.
    function testBaseIsNotTheFirstSupportedNetwork() external view {
        assertNotEq(declaration().networks[0], LibRainDeploy.BASE);
    }

    /// The absent release is reported on the one network it is required on.
    function testNotRequiredNetworksAreSkipped() external {
        vm.etch(secondDeployedAddress(), hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.BASE, secondDeployedAddress()
            )
        );
        this.checkReleasedLive();
    }

    /// A suite required everywhere is still checked on the first network.
    function testRequiredSuiteIsStillCheckedEverywhere() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS
            )
        );
        this.checkReleasedLive();
    }

    /// External wrapper for `checkDeployedOnSupportedNetworks` over the released suites.
    function checkReleasedLive() external {
        checkDeployedOnSupportedNetworks(declaration(), declaration().released);
    }
}
