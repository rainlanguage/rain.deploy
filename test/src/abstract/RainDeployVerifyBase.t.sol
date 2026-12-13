// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {DerivedDeploy, RainDeployVerifyBase} from "../../../src/abstract/RainDeployVerifyBase.sol";
import {
    DependencyCycle,
    DependencyRuntimeCodeMismatch,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    NetworkDependency,
    UnknownDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExampleDeploySuites} from "../../abstract/ExampleDeploySuites.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {MockDependentDeployable} from "../../concrete/MockDependentDeployable.sol";
import {
    CREATION_CODE as CONFIG_REGISTRY_CREATION_CODE,
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_DEPLOYED_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "../../../src/generated/candidate/ConfigRegistry.sol";

/// @title RainDeployVerifyBaseTest
/// @notice What the derivation RETURNS, read directly, which no other group asks it for.
contract RainDeployVerifyBaseTest is ExampleDeploySuites, RainDeployVerifyBase {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        addExample(d);
        d.externalDeployments = new ExternalDeployment[](3);
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: FIRST_DEPENDENCY,
            codeHash: keccak256(type(MockDeployable).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode)
        });
        d.externalDeployments[1] = ExternalDeployment({
            deployedAddress: SECOND_DEPENDENCY,
            codeHash: keccak256(type(MockDeployable).runtimeCode),
            runtimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode)
        });
        d.externalDeployments[2] = ExternalDeployment({
            deployedAddress: LibRainDeploy.ZOLTU_FACTORY,
            codeHash: LibRainDeploy.ZOLTU_FACTORY_CODEHASH,
            runtimeCode: LibLazyBytes.inlined(LibRainDeploy.ZOLTU_FACTORY_BYTECODE)
        });
        return d;
    }

    /// The derivation MUST come from the creation code and the key, and from
    /// nothing else the suite records.
    ///
    /// The suite here records a deliberately wrong address, code hash and
    /// runtime code beside a real creation code, which is the shape of every
    /// snapshot the internal-consistency group exists to catch. A derivation
    /// that read any of those fields would agree with the snapshot by
    /// construction, and that group would be comparing a value against itself.
    function testDerivationReadsTheCreationCodeAndNotTheRecordedFields() external {
        DeploySuite memory suite = DeploySuite({
            networks: LibRainDeploy.supportedNetworks(),
            suite: "a-declared-key",
            creationCode: LibLazyBytes.inlined(CONFIG_REGISTRY_CREATION_CODE),
            storedDeployedAddress: address(0xdead),
            storedBytecodeHash: bytes32(uint256(1)),
            storedRuntimeCode: LibLazyBytes.inlined(hex"00"),
            artifactPath: "src/concrete/ConfigRegistry.sol:ConfigRegistry",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });

        DeployDeclaration memory d = declaration();
        DerivedDeploy memory derived = deriveDeployment(d, LibRainDeployDeclaration.emptyIndex(), suite);

        assertEq(derived.suite, "a-declared-key");
        assertEq(derived.deployedAddresses.length, suite.networks.length);
        assertEq(derived.bytecodeHashes.length, suite.networks.length);
        for (uint256 i = 0; i < derived.deployedAddresses.length; i++) {
            assertEq(derived.deployedAddresses[i], CONFIG_REGISTRY_DEPLOYED_ADDRESS);
            assertEq(derived.bytecodeHashes[i], keccak256(CONFIG_REGISTRY_RUNTIME_CODE));
        }

        // The recorded fields really were something else, so agreeing with the
        // creation code is a different answer from echoing them back.
        assertNotEq(derived.deployedAddresses[0], suite.storedDeployedAddress);
        assertNotEq(derived.bytecodeHashes[0], suite.storedBytecodeHash);
        assertNotEq(derived.bytecodeHashes[0], keccak256(suite.storedRuntimeCode.get()));
    }

    /// @dev An address no test puts anything at, for a declaration to name.
    address constant FIRST_DEPENDENCY = address(0xdef1);

    /// @dev A second, so a one-entry list cannot pass for a whole-list read.
    address constant SECOND_DEPENDENCY = address(0xdef2);

    /// The creation code of `MockDependentDeployable` over the addresses its
    /// constructor will read.
    /// @param dependencies The addresses the constructor will read.
    /// @return The creation code.
    function dependentCreationCode(address[] memory dependencies) internal pure returns (bytes memory) {
        return abi.encodePacked(type(MockDependentDeployable).creationCode, abi.encode(dependencies));
    }

    /// A suite over `dependentCreationCode`, with deliberately wrong pins: right
    /// ones would let an etch of `storedRuntimeCode` pass every assertion.
    /// @param creationCode The suite's creation code.
    /// @param dependencies The suite's declared dependencies.
    /// @return The suite.
    function dependentSuite(bytes memory creationCode, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        return DeploySuite({
            networks: LibRainDeploy.supportedNetworks(),
            suite: "a-dependent-key",
            creationCode: LibLazyBytes.inlined(creationCode),
            storedDeployedAddress: address(0xdead),
            storedBytecodeHash: bytes32(uint256(1)),
            storedRuntimeCode: LibLazyBytes.inlined(hex"00"),
            artifactPath: "test/concrete/MockDependentDeployable.sol:MockDependentDeployable",
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// A declaration putting `MockDeployable`'s runtime code at each of
    /// `addresses`.
    /// @param addresses The dependency addresses.
    /// @return The declaration.
    function mockDeployableDependencies(address[] memory addresses) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](addresses.length);
        for (uint256 i = 0; i < addresses.length; i++) {
            dependencies[i] = DeployDependency({
                deployedAddress: addresses[i], codeHash: keccak256(type(MockDeployable).runtimeCode)
            });
        }
        return dependencies;
    }

    /// The two dependency addresses, in declaration order.
    /// @return The addresses.
    function twoDependencies() internal pure returns (address[] memory) {
        address[] memory addresses = new address[](2);
        addresses[0] = FIRST_DEPENDENCY;
        addresses[1] = SECOND_DEPENDENCY;
        return addresses;
    }

    /// Every chain `derived` covers MUST derive `expected`.
    function assertEveryChainDerives(DerivedDeploy memory derived, bytes32 expected) internal pure {
        assertGt(derived.chainIds.length, 0);
        for (uint256 i = 0; i < derived.chainIds.length; i++) {
            assertEq(LibRainDeploy.derivedBytecodeHash(derived, derived.chainIds[i]), expected);
        }
    }

    /// External wrapper, so a derivation that cannot run its constructor is a
    /// failed CALL rather than a reverted test.
    /// @param encodedSuite The suite to derive.
    /// @return The derivation.
    function externalDeriveDeployment(EncodableDeploySuite memory encodedSuite)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declaration();
        return deriveDeployment(d, LibRainDeployDeclaration.emptyIndex(), suite);
    }

    /// A suite whose CONSTRUCTOR reads a dependency MUST derive, against the
    /// runtime code its own declaration carries.
    function testDerivationEtchesTheDeclaredDependencies() external {
        address[] memory addresses = new address[](1);
        addresses[0] = FIRST_DEPENDENCY;
        bytes memory creationCode = dependentCreationCode(addresses);

        DeployDeclaration memory d = declaration();
        DerivedDeploy memory derived = deriveDeployment(
            d,
            LibRainDeployDeclaration.emptyIndex(),
            dependentSuite(creationCode, mockDeployableDependencies(addresses))
        );

        assertEq(derived.deployedAddresses[0], LibRainDeploy.zoltuAddress(creationCode));
        assertEveryChainDerives(derived, keccak256(type(MockDependentDeployable).runtimeCode));

        assertEq(FIRST_DEPENDENCY.code.length, 0, "the dependency etch survived the derivation");
        assertEq(derived.deployedAddresses[0].code.length, 0, "the local deploy survived the derivation");
    }

    /// The same creation code with a declaration carrying nothing MUST fail, so
    /// the etch is what makes the derivation above possible.
    function testDerivationOfAnUndeclaredDependencyCannotRunTheConstructor() external {
        address[] memory addresses = new address[](1);
        addresses[0] = FIRST_DEPENDENCY;

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployFailed.selector, false, address(0)));
        this.externalDeriveDeployment(
            LibEncodableDeploySuite.encodable(
                dependentSuite(dependentCreationCode(addresses), new DeployDependency[](0))
            )
        );
    }

    /// EVERY declared dependency MUST be etched, not the first of them.
    function testDerivationEtchesEveryDeclaredDependency() external {
        address[] memory addresses = twoDependencies();
        bytes memory creationCode = dependentCreationCode(addresses);

        DeployDeclaration memory d = declaration();
        DerivedDeploy memory derived = deriveDeployment(
            d,
            LibRainDeployDeclaration.emptyIndex(),
            dependentSuite(creationCode, mockDeployableDependencies(addresses))
        );

        assertEq(derived.deployedAddresses[0], LibRainDeploy.zoltuAddress(creationCode));
        assertEveryChainDerives(derived, keccak256(type(MockDependentDeployable).runtimeCode));

        assertEq(FIRST_DEPENDENCY.code.length, 0, "the first dependency etch survived the derivation");
        assertEq(SECOND_DEPENDENCY.code.length, 0, "the second dependency etch survived the derivation");
    }

    /// A declaration carrying only the first of two MUST fail, so the second
    /// entry is load-bearing in the test above.
    function testDerivationOfAPartlyDeclaredDependencyListFails() external {
        address[] memory declared = new address[](1);
        declared[0] = FIRST_DEPENDENCY;

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployFailed.selector, false, address(0)));
        this.externalDeriveDeployment(
            LibEncodableDeploySuite.encodable(
                dependentSuite(dependentCreationCode(twoDependencies()), mockDeployableDependencies(declared))
            )
        );
    }

    /// The SUBJECT is never etched: a declared dependency at its address is a
    /// cycle, refused before anything is etched.
    function testDerivationRefusesADependencyAtTheSubjectsAddress() external {
        address[] memory addresses = new address[](1);
        addresses[0] = FIRST_DEPENDENCY;
        bytes memory creationCode = dependentCreationCode(addresses);
        address subject = LibRainDeploy.zoltuAddress(creationCode);

        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({
            deployedAddress: FIRST_DEPENDENCY, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
        // The subject's own address, carrying code that is not the subject's.
        dependencies[1] =
            DeployDependency({deployedAddress: subject, codeHash: keccak256(type(MockDeployable).runtimeCode)});

        vm.expectRevert(abi.encodeWithSelector(DependencyCycle.selector, "a-dependent-key"));
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(dependentSuite(creationCode, dependencies)));
    }

    /// A declared Zoltu factory whose code hash is not the factory's is refused, so the declaration cannot replace
    /// the factory the derivation deploys THROUGH.
    function testDerivationDoesNotLetTheDeclarationReplaceTheZoltuFactory() external {
        address[] memory addresses = new address[](1);
        addresses[0] = FIRST_DEPENDENCY;

        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({
            deployedAddress: FIRST_DEPENDENCY, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
        dependencies[1] = DeployDependency({
            deployedAddress: LibRainDeploy.ZOLTU_FACTORY, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                "a-dependent-key",
                LibRainDeploy.ZOLTU_FACTORY,
                keccak256(type(MockDeployable).runtimeCode),
                LibRainDeploy.ZOLTU_FACTORY_CODEHASH
            )
        );
        this.externalDeriveDeployment(
            LibEncodableDeploySuite.encodable(dependentSuite(dependentCreationCode(addresses), dependencies))
        );
    }

    /// The Zoltu factory declared with its true code hash is a legitimate dependency: the derivation proceeds and
    /// the factory is not replaced.
    function testDerivationAcceptsTheZoltuFactoryDeclaredWithItsTrueCodeHash() external {
        address[] memory addresses = new address[](1);
        addresses[0] = FIRST_DEPENDENCY;
        bytes memory creationCode = dependentCreationCode(addresses);

        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({
            deployedAddress: FIRST_DEPENDENCY, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
        dependencies[1] = DeployDependency({
            deployedAddress: LibRainDeploy.ZOLTU_FACTORY, codeHash: LibRainDeploy.ZOLTU_FACTORY_CODEHASH
        });

        bytes32 factoryCodeHash = LibRainDeploy.ZOLTU_FACTORY.codehash;
        DeployDeclaration memory d = declaration();
        DerivedDeploy memory derived =
            deriveDeployment(d, LibRainDeployDeclaration.emptyIndex(), dependentSuite(creationCode, dependencies));

        assertEq(derived.deployedAddresses[0], LibRainDeploy.zoltuAddress(creationCode));
        assertEveryChainDerives(derived, keccak256(type(MockDependentDeployable).runtimeCode));
        assertEq(LibRainDeploy.ZOLTU_FACTORY.codehash, factoryCodeHash, "the derivation replaced the Zoltu factory");
    }

    /// A dependency at an address no suite or external deployment declares code for has no code to place, so the
    /// derivation refuses it rather than deriving against a presence marker.
    function testDerivationRefusesADependencyWithNoDeclaredCode() external {
        address undeclared = address(0xdef3);
        address[] memory addresses = new address[](1);
        addresses[0] = undeclared;

        DeployDependency[] memory dependencies = new DeployDependency[](1);
        dependencies[0] =
            DeployDependency({deployedAddress: undeclared, codeHash: keccak256(type(MockDeployable).runtimeCode)});

        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "a-dependent-key", undeclared));
        this.externalDeriveDeployment(
            LibEncodableDeploySuite.encodable(dependentSuite(dependentCreationCode(addresses), dependencies))
        );
    }
}
