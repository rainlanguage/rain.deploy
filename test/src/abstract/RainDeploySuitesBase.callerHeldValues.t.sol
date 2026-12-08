// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibMockNetworkRecord, MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";
import {MockCreate2DeploySuites} from "../../abstract/MockCreate2DeploySuites.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";

/// @title RainDeploySuitesBaseCallerHeldValuesTest
/// @notice Internal calls share memory, so a caller holding a value before a call sees exactly the documented effect:
/// a mutator changes its first argument in place and nothing else; a function returning a struct hands back one the
/// caller can change without changing the declaration.
contract RainDeploySuitesBaseCallerHeldValuesTest is Test, MockCreate2DeploySuites {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibMockCreate2Mechanism.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        addMockCreate2(d);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = zoltuRelease();
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    function zoltuRelease() internal pure returns (DeploySuite memory) {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "mock-deployable@0_0_1",
            type(MockDeployable).creationCode,
            type(MockDeployable).runtimeCode,
            "test/concrete/MockDeployable.sol:MockDeployable"
        );
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return suite;
    }

    function declarationHash(DeployDeclaration memory d) internal pure returns (bytes32) {
        return keccak256(abi.encode(d.released, d.networks));
    }

    function chainIds(uint256 chainId) internal pure returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = chainId;
        return ids;
    }

    function testAddUnrecordedNetworksWidensTheCallersMockSuiteAndNothingElse() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = mockRelease();
        DeploySuite memory declared = mockExtendedRelease();
        uint256[] memory ids = chainIds(8453);
        bytes32 declaredBefore = keccak256(abi.encode(declared));
        bytes32 idsBefore = keccak256(abi.encode(ids));
        bytes32 declarationBefore = declarationHash(d);

        addUnrecordedNetworks(d, suite, declared, ids);

        assertEq(suite.networks.length, 3);
        assertEq(suite.networks[2], LibRainDeploy.BASE);
        assertEq(LibMockCreate2Mechanism.decode(suite).networks.length, 3);
        assertEq(keccak256(abi.encode(declared)), declaredBefore);
        assertEq(keccak256(abi.encode(ids)), idsBefore);
        assertEq(declarationHash(d), declarationBefore);
    }

    function testAddUnrecordedNetworksLeavesEveryZoltuValueUnchanged() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = zoltuRelease();
        DeploySuite memory declared = zoltuRelease();
        declared.networks = LibRainDeploy.supportedNetworks();
        uint256[] memory ids = chainIds(8453);
        bytes32 suiteBefore = keccak256(abi.encode(suite));
        bytes32 declaredBefore = keccak256(abi.encode(declared));
        bytes32 declarationBefore = declarationHash(d);

        addUnrecordedNetworks(d, suite, declared, ids);

        assertEq(keccak256(abi.encode(suite)), suiteBefore);
        assertEq(keccak256(abi.encode(declared)), declaredBefore);
        assertEq(declarationHash(d), declarationBefore);
    }

    function testAddRecordedNetworksWidensTheCallersMockSuiteAndNotTheDeclaration() external {
        string memory root = "test/generated-snapshot/mock-create2-caller-held";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        try vm.removeDir(root, true) {} catch {}
        sMockRecordRoot = root;
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = mockRelease();
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(56);
        LibMockNetworkRecord.write(vm, root, suite.suite, recorded);
        bytes32 declarationBefore = declarationHash(d);

        addRecordedNetworks(d, suite);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertEq(suite.networks.length, 3);
        assertEq(suite.networks[2], LibRainDeploy.BSC);
        assertEq(LibMockCreate2Mechanism.decode(suite).networks.length, 3);
        assertEq(declarationHash(d), declarationBefore);
        assertEq(d.released[0].networks.length, 2);
    }

    function testAddRecordedNetworksLeavesEveryZoltuValueUnchanged() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = zoltuRelease();
        bytes32 suiteBefore = keccak256(abi.encode(suite));
        bytes32 declarationBefore = declarationHash(d);

        addRecordedNetworks(d, suite);

        assertEq(keccak256(abi.encode(suite)), suiteBefore);
        assertEq(declarationHash(d), declarationBefore);
    }

    function testAddDeclaredNetworksLeavesTheDeclarationUnchanged() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = mockRelease();
        uint256[] memory ids = chainIds(8453);
        bytes32 idsBefore = keccak256(abi.encode(ids));
        bytes32 declarationBefore = declarationHash(d);

        addDeclaredNetworks(d, suite, ids);

        assertEq(suite.networks.length, 2);
        assertEq(keccak256(abi.encode(ids)), idsBefore);
        assertEq(declarationHash(d), declarationBefore);
    }

    function testAddDeclaredNetworksLeavesEveryZoltuValueUnchanged() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = zoltuRelease();
        bytes32 suiteBefore = keccak256(abi.encode(suite));
        bytes32 declarationBefore = declarationHash(d);

        addDeclaredNetworks(d, suite, chainIds(8453));

        assertEq(keccak256(abi.encode(suite)), suiteBefore);
        assertEq(declarationHash(d), declarationBefore);
    }

    function testAddReleasedLeavesTheCallersSuitesUnfilledAndUnshared() external view {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        DeploySuite[] memory suites = new DeploySuite[](2);
        suites[0] = zoltuRelease();
        suites[0].networks = new string[](0);
        suites[1] = zoltuRelease();
        string[] memory explicitNetworks = suites[1].networks;
        string memory explicitFirst = explicitNetworks[0];
        DeploySuite[] memory heldReleased = d.released;

        LibRainDeployDeclaration.addReleased(d, suites);

        assertEq(suites[0].networks.length, 0);
        assertEq(d.released[0].networks, d.networks);
        d.networks[0] = "changed";
        assertEq(d.released[0].networks[0], LibRainDeploy.supportedNetworks()[0]);
        assertEq(suites[1].networks, explicitNetworks);
        explicitNetworks[0] = "changed";
        assertEq(d.released[1].networks[0], explicitFirst);
        assertEq(heldReleased.length, 0);
        assertEq(d.released.length, 2);
    }
}
