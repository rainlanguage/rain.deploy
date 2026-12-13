// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../../test/lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibExtrospectBytecode} from "rain-extrospection-0.1.33/src/lib/LibExtrospectBytecode.sol";
import {DeployDeclaration, DeploySuite, UnexpectedMechanismData} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {NetworkDependency, LibRainDeploy, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

contract LibRainDeployZoltuMechanismReferencesTest is Test {
    uint160 constant PUSHED = 0xc0ffee0000000000000000000000000000c0de;

    /// Pushes `PUSHED` then stops before a data contract payload that would push `PUSHED + 1`.
    function creationCode() internal pure returns (bytes memory) {
        return bytes.concat(hex"73", bytes20(PUSHED), hex"00", hex"73", bytes20(PUSHED + 1));
    }

    function suiteOf(bytes memory code) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: "zoltu-references",
            creationCode: LibLazyBytes.inlined(code),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(code),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function references(EncodableDeploySuite memory encodedSuite, uint256[] memory chainIds)
        external
        view
        returns (uint256[][] memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d;
        return LibRainDeployZoltuMechanism.references(d, suite, chainIds);
    }

    function testReferencesAreTheReachableConstantsOnEveryChain(uint256 chainId) external view {
        DeploySuite memory suite = suiteOf(creationCode());
        uint256[] memory expected = new uint256[](1);
        expected[0] = uint256(PUSHED);
        assertEq(LibExtrospectBytecode.scanConstantsReachableInBytecode(suite.creationCode.get()), expected);
        SupportedNetwork[] memory configs = LibRainDeploy.supportedNetworkConfigs();
        uint256[] memory chainIds = new uint256[](configs.length + 1);
        for (uint256 i = 0; i < configs.length; i++) {
            chainIds[i] = configs[i].chainId;
        }
        chainIds[configs.length] = chainId;
        uint256[][] memory perChain = this.references(LibEncodableDeploySuite.encodable(suite), chainIds);
        assertEq(perChain.length, chainIds.length);
        for (uint256 i = 0; i < perChain.length; i++) {
            assertEq(perChain[i], expected);
        }
    }

    function testReferencesRefuseOtherMechanismData() external {
        DeploySuite memory suite = suiteOf(creationCode());
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(bytes32(0)));
        vm.expectRevert(abi.encodeWithSelector(UnexpectedMechanismData.selector, suite.suite));
        this.references(LibEncodableDeploySuite.encodable(suite), new uint256[](1));
    }
}
