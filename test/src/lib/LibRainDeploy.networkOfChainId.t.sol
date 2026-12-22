// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";

contract LibRainDeployNetworkOfChainIdTest is Test {
    function externalNetworkOfChainId(uint256 chainId) external pure returns (SupportedNetwork memory) {
        return LibRainDeploy.networkOfChainId(chainId);
    }

    function testNetworkOfChainIdReturnsEachCatalogueEntry() external pure {
        SupportedNetwork[] memory catalogue = LibRainDeploy.supportedNetworkConfigs();
        assertGt(catalogue.length, 0);
        for (uint256 i = 0; i < catalogue.length; i++) {
            assertEq(abi.encode(LibRainDeploy.networkOfChainId(catalogue[i].chainId)), abi.encode(catalogue[i]));
        }
    }

    function testNetworkOfChainIdRevertsOutsideTheCatalogue(uint256 chainId) external {
        SupportedNetwork[] memory catalogue = LibRainDeploy.supportedNetworkConfigs();
        for (uint256 i = 0; i < catalogue.length; i++) {
            vm.assume(chainId != catalogue[i].chainId);
        }
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.ChainIdNotInCatalogue.selector, chainId));
        this.externalNetworkOfChainId(chainId);
    }

    function testEveryCatalogueEntryHasAGraphNetworkNoOtherEntryShares() external pure {
        SupportedNetwork[] memory catalogue = LibRainDeploy.supportedNetworkConfigs();
        for (uint256 i = 0; i < catalogue.length; i++) {
            assertGt(bytes(catalogue[i].graphNetwork).length, 0, catalogue[i].name);
            for (uint256 j = 0; j < i; j++) {
                assertNotEq(catalogue[i].graphNetwork, catalogue[j].graphNetwork);
            }
        }
    }

    function testEveryNetworkOfTheFrameworkSubgraphIsTheGraphNetworkOfExactlyOneCatalogueEntry() external view {
        string[] memory networks = vm.parseJsonKeys(vm.readFile("subgraph/networks.json"), "$");
        assertGt(networks.length, 0);
        SupportedNetwork[] memory catalogue = LibRainDeploy.supportedNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 entries = 0;
            for (uint256 j = 0; j < catalogue.length; j++) {
                if (keccak256(bytes(catalogue[j].graphNetwork)) == keccak256(bytes(networks[i]))) entries++;
            }
            assertEq(entries, 1, networks[i]);
        }
    }
}
