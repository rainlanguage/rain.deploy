// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDeclaration,
    DeploySuite,
    ExternalDeployment,
    UnknownDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockBoundOwner} from "../../concrete/MockBoundOwner.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";

contract LibRainDeployDeclarationPlaceDeploymentTest is Test {
    address constant OWNER = address(0x0123);
    address constant EXTERNAL = address(0xe0);

    function ownedSuite() internal pure returns (DeploySuite memory) {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "owned",
            bytes.concat(type(MockBoundOwner).creationCode, abi.encode(OWNER)),
            type(MockBoundOwner).runtimeCode,
            ""
        );
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return suite;
    }

    /// Releases `owned`, with `EXTERNAL` as the one foreign deployment.
    function placeDeploymentOf(EncodableDeploySuite memory encodedOwned, string memory declaring, address deployment)
        external
        returns (string memory)
    {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        d.externalDeployments = new ExternalDeployment[](1);
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: EXTERNAL,
            codeHash: keccak256(type(MockBoundOwner).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockBoundOwner).runtimeCode)
        });
        d.released = new DeploySuite[](1);
        d.released[0] = encodedOwned.lazy();
        return LibRainDeployDeclaration.placeDeployment(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
            }),
            declaring,
            deployment
        );
    }

    function testASuitesDeploymentIsPlacedByItsOwnLocalDeploy() external {
        DeploySuite memory owned = ownedSuite();
        string memory placer =
            this.placeDeploymentOf(LibEncodableDeploySuite.encodable(owned), "declaring", owned.storedDeployedAddress);
        assertEq(placer, "owned");
        assertEq(owned.storedDeployedAddress.code, type(MockBoundOwner).runtimeCode);
        assertEq(MockBoundOwner(owned.storedDeployedAddress).owner(), OWNER);
    }

    function testAnExternalDeploymentIsPlacedByEtchingItsRuntimeCode() external {
        string memory placer =
            this.placeDeploymentOf(LibEncodableDeploySuite.encodable(ownedSuite()), "declaring", EXTERNAL);
        assertEq(placer, "declaring");
        assertEq(EXTERNAL.code, type(MockBoundOwner).runtimeCode);
        assertEq(MockBoundOwner(EXTERNAL).owner(), address(0));
    }

    function testAnUndeclaredDeploymentIsRefusedNamingTheDeclaringSuite() external {
        address undeclared = address(0xdead);
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "declaring", undeclared));
        this.placeDeploymentOf(LibEncodableDeploySuite.encodable(ownedSuite()), "declaring", undeclared);
    }
}
