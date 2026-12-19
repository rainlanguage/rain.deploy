// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DependencyRuntimeCodeMismatch,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockBoundOwner} from "../../concrete/MockBoundOwner.sol";
import {MockConstructorCreator} from "../../concrete/MockConstructorCreator.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";

contract LibRainDeployDeclarationEtchDependencyClosureTest is Test {
    address constant OWNER = address(0x0123);
    address constant EXTERNAL = address(0xe0);

    function zoltuSuiteOf(string memory key, bytes memory creationCode, bytes memory runtimeCode)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(key, creationCode, runtimeCode, "");
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return suite;
    }

    function ownedSuite() internal pure returns (DeploySuite memory) {
        return zoltuSuiteOf(
            "owned",
            bytes.concat(type(MockBoundOwner).creationCode, abi.encode(OWNER)),
            type(MockBoundOwner).runtimeCode
        );
    }

    function dependentSuite(string memory key, address dependency, bytes memory declaredRuntimeCode)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = zoltuSuiteOf(
            key, bytes.concat(type(MockDeployable).creationCode, bytes(key)), type(MockDeployable).runtimeCode
        );
        DeployDependency[] memory declaredDependencies = new DeployDependency[](1);
        declaredDependencies[0] =
            DeployDependency({deployedAddress: dependency, codeHash: keccak256(declaredRuntimeCode)});
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(declaredDependencies, suite.networks));
        return suite;
    }

    function otherSuite() internal pure returns (DeploySuite memory) {
        return dependentSuite("other", EXTERNAL, type(MockBoundOwner).runtimeCode);
    }

    /// Releases `first`, `a` and `b`, and `EXTERNAL` as the one foreign deployment.
    function declarationOf(DeploySuite memory first, DeploySuite memory a, DeploySuite memory b)
        internal
        pure
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        d.externalDeployments = new ExternalDeployment[](1);
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: EXTERNAL,
            codeHash: keccak256(type(MockBoundOwner).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockBoundOwner).runtimeCode)
        });
        d.released = new DeploySuite[](3);
        d.released[0] = first;
        d.released[1] = a;
        d.released[2] = b;
        return d;
    }

    function deployLocallyOf(
        EncodableDeploySuite memory encodedReleased,
        EncodableDeploySuite memory encodedA,
        EncodableDeploySuite memory encodedB,
        EncodableDeploySuite memory encodedSuite
    ) external returns (address) {
        DeploySuite memory released = encodedReleased.lazy();
        DeploySuite memory a = encodedA.lazy();
        DeploySuite memory b = encodedB.lazy();
        DeploySuite memory suite = encodedSuite.lazy();
        return LibRainDeployZoltuMechanism.deployLocally(
            LocalDeployContext({
                d: declarationOf(released, a, b),
                index: LibRainDeployDeclaration.emptyIndex(),
                vm: vm,
                network: suite.networks[0]
            }),
            suite
        );
    }

    function testOwnSuiteDependencyCarriesItsConstructedStorage() external {
        DeploySuite memory owned = ownedSuite();
        DeploySuite memory subject =
            dependentSuite("subject", owned.storedDeployedAddress, type(MockBoundOwner).runtimeCode);

        address deployed = this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(owned),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(otherSuite()),
            LibEncodableDeploySuite.encodable(subject)
        );

        assertEq(deployed.code, type(MockDeployable).runtimeCode);
        assertEq(owned.storedDeployedAddress.code, type(MockBoundOwner).runtimeCode);
        assertEq(MockBoundOwner(owned.storedDeployedAddress).owner(), OWNER);
    }

    function testDependencyReachedByTwoSuitesKeepsItsConstructedStorage() external {
        DeploySuite memory owned = ownedSuite();
        DeploySuite memory first =
            dependentSuite("first", owned.storedDeployedAddress, type(MockBoundOwner).runtimeCode);
        DeploySuite memory second =
            dependentSuite("second", owned.storedDeployedAddress, type(MockBoundOwner).runtimeCode);

        this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(owned),
            LibEncodableDeploySuite.encodable(first),
            LibEncodableDeploySuite.encodable(second),
            LibEncodableDeploySuite.encodable(owned)
        );
        assertEq(MockBoundOwner(owned.storedDeployedAddress).owner(), OWNER);

        address firstDeployed = this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(owned),
            LibEncodableDeploySuite.encodable(first),
            LibEncodableDeploySuite.encodable(second),
            LibEncodableDeploySuite.encodable(first)
        );
        assertEq(MockBoundOwner(owned.storedDeployedAddress).owner(), OWNER);

        address secondDeployed = this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(owned),
            LibEncodableDeploySuite.encodable(first),
            LibEncodableDeploySuite.encodable(second),
            LibEncodableDeploySuite.encodable(second)
        );
        assertEq(MockBoundOwner(owned.storedDeployedAddress).owner(), OWNER);
        assertEq(owned.storedDeployedAddress.code, type(MockBoundOwner).runtimeCode);
        assertEq(firstDeployed.code, type(MockDeployable).runtimeCode);
        assertEq(secondDeployed.code, type(MockDeployable).runtimeCode);
    }

    function testOwnSuiteDependencyRefusesARuntimeCodeOtherThanItsDeclared() external {
        DeploySuite memory owned = ownedSuite();
        bytes memory declared = hex"aa";
        DeploySuite memory subject = dependentSuite("subject", owned.storedDeployedAddress, declared);

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                "owned",
                owned.storedDeployedAddress,
                keccak256(declared),
                keccak256(type(MockBoundOwner).runtimeCode)
            )
        );
        this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(owned),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(otherSuite()),
            LibEncodableDeploySuite.encodable(subject)
        );
    }

    function testForeignDependencyIsEtchedWithoutConstructorStorage() external {
        DeploySuite memory subject = dependentSuite("subject", EXTERNAL, type(MockBoundOwner).runtimeCode);

        this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(ownedSuite()),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(otherSuite()),
            LibEncodableDeploySuite.encodable(subject)
        );

        assertEq(EXTERNAL.code, type(MockBoundOwner).runtimeCode);
        assertEq(MockBoundOwner(EXTERNAL).owner(), address(0));
    }

    function deployLocallyAmong(
        EncodableDeploySuite memory encodedReleased,
        EncodableDeploySuite memory encodedSuite,
        EncodableExternalDeployment[] memory encodedExternals
    ) external returns (address) {
        DeploySuite memory released = encodedReleased.lazy();
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationOf(released, suite, otherSuite());
        d.externalDeployments = LibEncodableDeploySuite.lazy(encodedExternals);
        return LibRainDeployZoltuMechanism.deployLocally(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: suite.networks[0]
            }),
            suite
        );
    }

    function testForeignDependencyIsEtchedWithTheRuntimeCodeOfTheExternalDeploymentAtItsAddress(bytes memory code)
        external
    {
        vm.assume(code.length > 0);
        address second = address(0xe1);
        ExternalDeployment[] memory externals = new ExternalDeployment[](3);
        externals[0] = ExternalDeployment({
            deployedAddress: EXTERNAL,
            codeHash: keccak256(type(MockBoundOwner).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockBoundOwner).runtimeCode)
        });
        externals[1] = ExternalDeployment({
            deployedAddress: second, codeHash: keccak256(code), runtimeCode: LibLazyBytes.inlined(code)
        });
        externals[2] = ExternalDeployment({
            deployedAddress: address(0xe2), codeHash: keccak256(hex"ee"), runtimeCode: LibLazyBytes.inlined(hex"ee")
        });
        DeploySuite memory subject = dependentSuite("subject", second, code);

        address deployed = this.deployLocallyAmong(
            LibEncodableDeploySuite.encodable(ownedSuite()),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(externals)
        );

        assertEq(deployed.code, type(MockDeployable).runtimeCode);
        assertEq(second.code, code);
        assertEq(EXTERNAL.code.length, 0);
        assertEq(address(0xe2).code.length, 0);
    }

    function testDependencyDeclaredOnlyOnAnotherNetworkIsNotEtched() external {
        DeploySuite memory subject = dependentSuite("subject", EXTERNAL, type(MockBoundOwner).runtimeCode);
        string[] memory polygon = new string[](1);
        polygon[0] = LibRainDeploy.POLYGON;
        DeployDependency[] memory declared = new DeployDependency[](1);
        declared[0] = subject.dependencies.get()[0].dependency;
        subject.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(declared, polygon));

        address deployed = this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(ownedSuite()),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(otherSuite()),
            LibEncodableDeploySuite.encodable(subject)
        );

        assertEq(deployed.code, type(MockDeployable).runtimeCode);
        assertEq(EXTERNAL.code.length, 0);
    }

    function testSuiteReachedTwiceInOneClosureIsPlacedOnce() external {
        DeploySuite memory creator = zoltuSuiteOf(
            "creator", type(MockConstructorCreator).creationCode, type(MockConstructorCreator).runtimeCode
        );
        DeploySuite memory mid =
            dependentSuite("mid", creator.storedDeployedAddress, type(MockConstructorCreator).runtimeCode);
        DeploySuite memory subject =
            dependentSuite("subject", creator.storedDeployedAddress, type(MockConstructorCreator).runtimeCode);
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = subject.dependencies.get()[0].dependency;
        dependencies[1] = DeployDependency({
            deployedAddress: mid.storedDeployedAddress, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
        subject.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, subject.networks));

        address deployed = this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(creator),
            LibEncodableDeploySuite.encodable(mid),
            LibEncodableDeploySuite.encodable(subject),
            LibEncodableDeploySuite.encodable(subject)
        );

        assertEq(deployed.code, type(MockDeployable).runtimeCode);
        assertEq(mid.storedDeployedAddress.code, type(MockDeployable).runtimeCode);
        assertEq(creator.storedDeployedAddress.code, type(MockConstructorCreator).runtimeCode);
        assertEq(
            address(MockConstructorCreator(creator.storedDeployedAddress).sCreated()).code,
            type(MockDeployable).runtimeCode
        );
    }
}
