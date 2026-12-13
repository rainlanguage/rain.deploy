// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibExtrospectBytecode} from "rain-extrospection-0.1.33/src/lib/LibExtrospectBytecode.sol";
import {DeployDeclaration, DeploySuite, UnexpectedMechanismData} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {NetworkDependency, LibRainDeploy, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";

contract LibRainDeployZoltuMechanismReferencesTest is Test {
    uint256 constant PUSHED = 0xc0ffee0000000000000000000000000000c0de;

    /// Pushes `PUSHED` then stops before a data contract payload that would push `PUSHED + 1`.
    function creationCode() internal pure returns (bytes memory) {
        return bytes.concat(hex"73", bytes20(uint160(PUSHED)), hex"00", hex"73", bytes20(uint160(PUSHED + 1)));
    }

    function suiteOf(bytes memory code) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: "zoltu-references",
            creationCode: code,
            storedDeployedAddress: LibRainDeploy.zoltuAddress(code),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: "",
            artifactPath: "",
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            describedByMeta: ""
        });
    }

    function references(DeploySuite memory suite, uint256 chainId) external pure returns (uint256[] memory) {
        DeployDeclaration memory d;
        return LibRainDeployZoltuMechanism.references(d, suite, chainId);
    }

    function testReferencesAreTheReachableConstantsOnEveryChain(uint256 chainId) external view {
        DeploySuite memory suite = suiteOf(creationCode());
        uint256[] memory expected = new uint256[](1);
        expected[0] = PUSHED;
        assertEq(LibExtrospectBytecode.scanConstantsReachableInBytecode(suite.creationCode), expected);
        assertEq(this.references(suite, chainId), expected);
        SupportedNetwork[] memory configs = LibRainDeploy.supportedNetworkConfigs();
        for (uint256 i = 0; i < configs.length; i++) {
            assertEq(this.references(suite, configs[i].chainId), expected);
        }
    }

    function testReferencesRefuseOtherMechanismData() external {
        DeploySuite memory suite = suiteOf(creationCode());
        suite.mechanismData = abi.encode(bytes32(0));
        vm.expectRevert(abi.encodeWithSelector(UnexpectedMechanismData.selector, suite.suite));
        this.references(suite, 1);
    }
}
