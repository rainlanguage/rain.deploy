// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    NetworkDependency,
    UnknownDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {
    DependencyRuntimeCodeMismatch,
    ExternalRuntimeCodeMismatch,
    UndeclaredDependency,
    ZeroRecordedAddress
} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {LibExtrospectBytecode} from "rain-extrospection-0.1.33/src/lib/LibExtrospectBytecode.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MOCK_EXTERNAL_RUNTIME_CODE, ReachingDeploySuites} from "../../abstract/ReachingDeploySuites.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../../lib/LibMockCreate2Mechanism.sol";
import {LibMockNetworkRecord, MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {MOCK_DEPLOYABLE_ADDRESS, MOCK_EXTERNAL_ADDRESS} from "../../concrete/MockReachingDeployable.sol";

bytes constant STOP = hex"00";

address constant PER_NETWORK_ADDRESS = address(uint160(uint256(keccak256("rain.deploy.mock.per-network"))));

address constant LATER_NETWORK_ADDRESS = address(uint160(uint256(keccak256("rain.deploy.mock.per-network.later"))));

/// @title RainDeployDeclarationChecksEmbeddedDependenciesTest
/// @notice A suite embeds an address its reachable creation code pushes or its mechanism data holds, and declares
/// every sibling and external deployment it embeds.
contract RainDeployDeclarationChecksEmbeddedDependenciesTest is ReachingDeploySuites {
    string constant SUITE = "mock-embedding";

    function declaration() internal view override returns (DeployDeclaration memory) {
        return declarationWith(
            suiteOf(
                bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
            )
        );
    }

    function declarationWith(DeploySuite memory suite) internal view returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        return declarationOver(d, suite);
    }

    function declarationOver(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (DeployDeclaration memory)
    {
        LibRainDeployDeclaration.extend(d);
        DeploySuite[] memory suites = new DeploySuite[](2);
        suites[0] = leafSuite("mock-deployable");
        suites[1] = suite;
        LibRainDeployDeclaration.addReleased(d, suites);
        d.externalDeployments = reachingExternalDeployments();
        return d;
    }

    function externalCheck(EncodableDeploySuite memory encodedSuite) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        checkEmbeddedDeploymentsAreDependencies(declarationWith(suite));
    }

    function externalCheckBeforeItsSibling(EncodableDeploySuite memory encodedSuite) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        (d.released[0], d.released[1]) = (d.released[1], d.released[0]);
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function externalCheckAmong(
        EncodableDeploySuite memory encodedSuite,
        EncodableExternalDeployment[] memory encodedExternals
    ) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        d.externalDeployments = LibEncodableDeploySuite.lazy(encodedExternals);
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function suiteOf(bytes memory creationCode, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        return DeploySuite({
            networks: new string[](0),
            suite: SUITE,
            creationCode: LibLazyBytes.inlined(creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(creationCode),
            storedBytecodeHash: keccak256(""),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "test/concrete/MockEmbedding.sol:MockEmbedding",
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function siblingDependency() internal pure returns (DeployDependency memory) {
        return DeployDependency({
            deployedAddress: MOCK_DEPLOYABLE_ADDRESS, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
    }

    function externalDependency() internal pure returns (DeployDependency memory) {
        return
            DeployDependency({deployedAddress: MOCK_EXTERNAL_ADDRESS, codeHash: keccak256(MOCK_EXTERNAL_RUNTIME_CODE)});
    }

    function only(DeployDependency memory dependency) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](1);
        deps[0] = dependency;
        return deps;
    }

    function both() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](2);
        deps[0] = siblingDependency();
        deps[1] = externalDependency();
        return deps;
    }

    /// `PUSH<width>` of `value`'s low `width` bytes.
    function push(uint256 value, uint256 width) internal pure returns (bytes memory) {
        bytes memory code = new bytes(width + 1);
        // forge-lint: disable-next-line(unsafe-typecast)
        code[0] = bytes1(uint8(0x5f + width));
        for (uint256 i = 0; i < width; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            code[width - i] = bytes1(uint8(value >> (8 * i)));
        }
        return code;
    }

    function pushAddress(address deployment) internal pure returns (bytes memory) {
        return push(uint160(deployment), 20);
    }

    /// The creation code `LibDataContract.contractCreationCode` builds of `data`.
    function dataContract(bytes memory data) internal pure returns (bytes memory) {
        // forge-lint: disable-next-line(unsafe-typecast)
        return abi.encodePacked(hex"61", uint16(data.length + 1), hex"80600c6000396000f300", data);
    }

    function mechanismNaming(address factory) internal pure returns (bytes memory) {
        return LibMockCreate2Mechanism.encode(
            MockCreate2Mechanism({
                factory: factory,
                salt: MOCK_CREATE2_SALT,
                perNetwork: false,
                networks: new MockNetworkDeploy[](0),
                root: ""
            })
        );
    }

    function checkUndeclared(DeploySuite memory suite, address deployment) internal {
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, deployment));
        this.externalCheck(LibEncodableDeploySuite.encodable(suite));
    }

    /// `creationCode` embeds nothing, so a suite of it declaring nothing passes.
    function checkEmbedsNothing(bytes memory creationCode) internal view {
        this.externalCheck(LibEncodableDeploySuite.encodable(suiteOf(creationCode, new DeployDependency[](0))));
    }

    function testDeclaredPushedDeploymentsPass() external view {
        checkEmbeddedDeploymentsAreDependencies(declaration());
    }

    function testReachablePushEmbedsAnUndeclaredSibling(uint256 width) external {
        width = bound(width, 20, 32);
        checkUndeclared(
            suiteOf(bytes.concat(push(uint160(MOCK_DEPLOYABLE_ADDRESS), width), STOP), only(externalDependency())),
            MOCK_DEPLOYABLE_ADDRESS
        );
    }

    function testReachablePushEmbedsAnUndeclaredExternalWithALeadingZeroByte(uint256 width) external {
        width = bound(width, 19, 32);
        checkUndeclared(
            suiteOf(bytes.concat(push(uint160(MOCK_EXTERNAL_ADDRESS), width), STOP), only(siblingDependency())),
            MOCK_EXTERNAL_ADDRESS
        );
    }

    function testSuiteMustDeclareAnExternalListedAfterAnother() external {
        ExternalDeployment[] memory externals = new ExternalDeployment[](2);
        externals[0] = ExternalDeployment({
            deployedAddress: address(0xdead), codeHash: keccak256(""), runtimeCode: LibLazyBytes.empty()
        });
        externals[1] = reachingExternalDeployments()[0];
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, MOCK_EXTERNAL_ADDRESS));
        this.externalCheckAmong(
            LibEncodableDeploySuite.encodable(
                suiteOf(bytes.concat(pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), new DeployDependency[](0))
            ),
            LibEncodableDeploySuite.encodable(externals)
        );
    }

    function testExternalDeploymentCarryingCodeOtherThanItsHashIsRefused(bytes memory runtimeCode, bool second)
        external
    {
        vm.assume(keccak256(runtimeCode) != keccak256(MOCK_EXTERNAL_RUNTIME_CODE));
        ExternalDeployment[] memory externals = new ExternalDeployment[](2);
        externals[0] = reachingExternalDeployments()[0];
        externals[1] = ExternalDeployment({
            deployedAddress: address(0xdead), codeHash: keccak256(hex"00"), runtimeCode: LibLazyBytes.inlined(hex"00")
        });
        uint256 changed = second ? 1 : 0;
        bytes32 codeHash = externals[changed].codeHash;
        externals[changed].runtimeCode = LibLazyBytes.inlined(runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                ExternalRuntimeCodeMismatch.selector,
                externals[changed].deployedAddress,
                codeHash,
                keccak256(runtimeCode)
            )
        );
        this.externalCheckAmong(
            LibEncodableDeploySuite.encodable(
                suiteOf(
                    bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
                )
            ),
            LibEncodableDeploySuite.encodable(externals)
        );
    }

    function testExternalDeploymentsCarryingCodeOfTheirHashPass() external view {
        ExternalDeployment[] memory externals = new ExternalDeployment[](2);
        externals[0] = reachingExternalDeployments()[0];
        externals[1] = ExternalDeployment({
            deployedAddress: address(0xdead), codeHash: keccak256(hex"00"), runtimeCode: LibLazyBytes.inlined(hex"00")
        });
        this.externalCheckAmong(
            LibEncodableDeploySuite.encodable(
                suiteOf(
                    bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
                )
            ),
            LibEncodableDeploySuite.encodable(externals)
        );
    }

    function testSuiteListedBeforeTheSiblingItEmbedsMustDeclareIt() external {
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, MOCK_DEPLOYABLE_ADDRESS));
        this.externalCheckBeforeItsSibling(
            LibEncodableDeploySuite.encodable(
                suiteOf(bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP), new DeployDependency[](0))
            )
        );
    }

    function testPushAfterAHaltAJumpCanPassEmbeds() external {
        bytes memory creationCode = bytes.concat(hex"6000600057005b", pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP);
        checkUndeclared(suiteOf(creationCode, new DeployDependency[](0)), MOCK_DEPLOYABLE_ADDRESS);
    }

    function testConstantHoldingTheAddressAmongOtherBytesIsNotEmbedded(uint256 above) external view {
        above = bound(above, 1, type(uint96).max);
        uint256 value = uint160(MOCK_DEPLOYABLE_ADDRESS);
        checkNotEmbedded(value << 96);
        checkNotEmbedded((above << 160) | value);
    }

    function testConstantOneBitFromTheAddressIsNotEmbedded() external view {
        uint256 value = uint160(MOCK_DEPLOYABLE_ADDRESS);
        for (uint256 bit = 0; bit < 160; bit++) {
            checkEmbedsNothing(bytes.concat(push(value ^ (2 ** bit), 20), STOP));
        }
    }

    function checkNotEmbedded(uint256 constantValue) internal view {
        checkEmbedsNothing(bytes.concat(push(constantValue, 32), STOP));
    }

    function holdsValue(uint256[] memory values, address needle) internal pure returns (bool) {
        for (uint256 i = 0; i < values.length; i++) {
            if (values[i] == uint256(uint160(needle))) {
                return true;
            }
        }
        return false;
    }

    function dataContractPushingBoth() internal pure returns (bytes memory) {
        bytes memory payload =
            bytes.concat(hex"5b", pushAddress(MOCK_DEPLOYABLE_ADDRESS), hex"5b", pushAddress(MOCK_EXTERNAL_ADDRESS));
        uint256[] memory pushed = LibExtrospectBytecode.scanConstantsReachableInBytecode(payload);
        assertTrue(holdsValue(pushed, MOCK_DEPLOYABLE_ADDRESS));
        assertTrue(holdsValue(pushed, MOCK_EXTERNAL_ADDRESS));
        return dataContract(payload);
    }

    function testDataContractDataNeedsNoDeclaration() external view {
        checkEmbeddedDeploymentsAreDependencies(
            declarationWith(suiteOf(dataContractPushingBoth(), new DeployDependency[](0)))
        );
    }

    function mockCreate2DeclarationWith(DeploySuite memory suite) internal view returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        LibMockCreate2Mechanism.extend(d);
        return declarationOver(d, suite);
    }

    function externalMockCreate2Check(EncodableDeploySuite memory encodedSuite) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        checkEmbeddedDeploymentsAreDependencies(mockCreate2DeclarationWith(suite));
    }

    function testMechanismDataEmbedsAnUndeclaredDeployment() external {
        DeploySuite memory suite = suiteOf(STOP, new DeployDependency[](0));
        suite.mechanismData = LibLazyBytes.inlined(mechanismNaming(MOCK_EXTERNAL_ADDRESS));
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, MOCK_EXTERNAL_ADDRESS));
        this.externalMockCreate2Check(LibEncodableDeploySuite.encodable(suite));
    }

    function testMechanismDataReachesADeclaredDependency() external view {
        DeploySuite memory suite = suiteOf(STOP, only(externalDependency()));
        suite.mechanismData = LibLazyBytes.inlined(mechanismNaming(MOCK_EXTERNAL_ADDRESS));
        checkEmbeddedDeploymentsAreDependencies(mockCreate2DeclarationWith(suite));
    }

    function testSuiteDeclaringADependencyNothingEmbedsPasses() external view {
        this.externalCheck(LibEncodableDeploySuite.encodable(suiteOf(STOP, only(siblingDependency()))));
        this.externalCheck(LibEncodableDeploySuite.encodable(suiteOf(STOP, only(externalDependency()))));
        this.externalCheck(
            LibEncodableDeploySuite.encodable(suiteOf(bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP), both()))
        );
        this.externalCheck(LibEncodableDeploySuite.encodable(suiteOf(dataContractPushingBoth(), both())));
    }

    string constant RELEASE = "mock-embedding@0_0_1";

    function releaseOf(bytes memory creationCode, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory release = suiteOf(creationCode, dependencies);
        release.suite = RELEASE;
        return release;
    }

    function externalCheckWithRelease(
        EncodableDeploySuite memory encodedRelease,
        EncodableDeploySuite memory encodedSuite
    ) external view {
        DeploySuite memory release = encodedRelease.lazy();
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = release;
        LibRainDeployDeclaration.addReleased(d, released);
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function embeddingBoth() internal pure returns (DeploySuite memory) {
        return
            suiteOf(
                bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
            );
    }

    function testReleaseDeclaringADependencyNothingEmbedsPasses() external view {
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(releaseOf(STOP, only(siblingDependency()))),
            LibEncodableDeploySuite.encodable(embeddingBoth())
        );
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(releaseOf(STOP, only(externalDependency()))),
            LibEncodableDeploySuite.encodable(embeddingBoth())
        );
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(
                releaseOf(bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP), both())
            ),
            LibEncodableDeploySuite.encodable(embeddingBoth())
        );
    }

    function testReleaseEmbeddingAnUndeclaredDeploymentIsRefused() external {
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, RELEASE, MOCK_DEPLOYABLE_ADDRESS));
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(
                releaseOf(bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP), only(externalDependency()))
            ),
            LibEncodableDeploySuite.encodable(embeddingBoth())
        );
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, RELEASE, MOCK_EXTERNAL_ADDRESS));
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(
                releaseOf(bytes.concat(pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), only(siblingDependency()))
            ),
            LibEncodableDeploySuite.encodable(embeddingBoth())
        );
    }

    function testTwoReleasesEachDeclaringADependencyNothingEmbedsPass() external view {
        this.externalCheckWithRelease(
            LibEncodableDeploySuite.encodable(releaseOf(STOP, only(siblingDependency()))),
            LibEncodableDeploySuite.encodable(suiteOf(bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), STOP), both()))
        );
    }

    string constant PER_NETWORK = "mock-per-network";

    string constant PER_NETWORK_RELEASE = "mock-per-network@0_0_1";

    function perNetworkChainId(uint256 index) internal pure returns (uint256) {
        return LibRainDeploy.supportedNetworkConfigs()[index].chainId;
    }

    function recording(address recorded) internal pure returns (address[] memory) {
        address[] memory addresses = new address[](1);
        addresses[0] = recorded;
        return addresses;
    }

    function recording(address first, address later) internal pure returns (address[] memory) {
        address[] memory addresses = new address[](2);
        addresses[0] = first;
        addresses[1] = later;
        return addresses;
    }

    /// A per-network sibling whose stored address is the zero sentinel and whose mechanism records `recorded[i]` on
    /// the declaration's `i`th network.
    function perNetworkSuite(address[] memory recorded) internal pure returns (DeploySuite memory) {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](recorded.length);
        for (uint256 i = 0; i < recorded.length; i++) {
            networks[i] = MockNetworkDeploy({chainId: perNetworkChainId(i), data: "", deployedAddress: recorded[i]});
        }
        return DeploySuite({
            networks: new string[](0),
            suite: PER_NETWORK,
            creationCode: LibLazyBytes.inlined(STOP),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(""),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "test/concrete/MockPerNetwork.sol:MockPerNetwork",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(
                LibMockCreate2Mechanism.encode(
                    MockCreate2Mechanism({
                        factory: MOCK_CREATE2_FACTORY,
                        salt: MOCK_CREATE2_SALT,
                        perNetwork: true,
                        networks: networks,
                        root: ""
                    })
                )
            ),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function perNetworkDeclarationWith(DeploySuite memory suite, address[] memory recorded)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = declarationWith(suite);
        LibMockCreate2Mechanism.extend(d);
        string[] memory networks = new string[](recorded.length);
        for (uint256 i = 0; i < recorded.length; i++) {
            networks[i] = LibMockCreate2Mechanism.networkName(perNetworkChainId(i));
        }
        LibRainDeployDeclaration.setNetworks(d, networks);
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = perNetworkSuite(recorded);
        LibRainDeployDeclaration.addReleased(d, suites);
        return d;
    }

    function externalPerNetworkCheck(EncodableDeploySuite memory encodedSuite, address[] memory recorded)
        external
        view
    {
        DeploySuite memory suite = encodedSuite.lazy();
        checkEmbeddedDeploymentsAreDependencies(perNetworkDeclarationWith(suite, recorded));
    }

    function testPerNetworkSiblingWithAZeroPushPasses() external view {
        bytes memory creationCode =
            bytes.concat(push(0, 32), pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP);
        checkEmbeddedDeploymentsAreDependencies(
            perNetworkDeclarationWith(suiteOf(creationCode, both()), recording(PER_NETWORK_ADDRESS))
        );
    }

    function testTwoPerNetworkReleasesRecordingTheSameAddressPass() external view {
        bytes memory creationCode =
            bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP);
        DeployDeclaration memory d =
            perNetworkDeclarationWith(suiteOf(creationCode, both()), recording(PER_NETWORK_ADDRESS));
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = perNetworkSuite(recording(PER_NETWORK_ADDRESS));
        released[0].suite = "mock-per-network@0_0_1";
        LibRainDeployDeclaration.addReleased(d, released);
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function testPushOfAPerNetworkSiblingAddressMustBeDeclared() external {
        bytes memory creationCode = bytes.concat(
            pushAddress(PER_NETWORK_ADDRESS),
            pushAddress(MOCK_DEPLOYABLE_ADDRESS),
            pushAddress(MOCK_EXTERNAL_ADDRESS),
            STOP
        );
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, PER_NETWORK_ADDRESS));
        this.externalPerNetworkCheck(
            LibEncodableDeploySuite.encodable(suiteOf(creationCode, both())), recording(PER_NETWORK_ADDRESS)
        );
    }

    function testPushOfAPerNetworkSiblingAddressOnALaterNetworkMustBeDeclared() external {
        bytes memory creationCode = bytes.concat(
            pushAddress(LATER_NETWORK_ADDRESS),
            pushAddress(MOCK_DEPLOYABLE_ADDRESS),
            pushAddress(MOCK_EXTERNAL_ADDRESS),
            STOP
        );
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, SUITE, LATER_NETWORK_ADDRESS));
        this.externalPerNetworkCheck(
            LibEncodableDeploySuite.encodable(suiteOf(creationCode, both())),
            recording(PER_NETWORK_ADDRESS, LATER_NETWORK_ADDRESS)
        );
    }

    /// `perNetworkDeclarationWith` on two networks, beside a per-network release cut on the first alone, which
    /// `addReleased` lists on both.
    function partlyRecordedDeclarationWith(DeploySuite memory suite, address recorded)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = perNetworkDeclarationWith(suite, recording(recorded, LATER_NETWORK_ADDRESS));
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = perNetworkSuite(recording(recorded));
        released[0].suite = PER_NETWORK_RELEASE;
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    function testSiblingDeploymentsSkipANetworkAReleaseListsButRecordsNothingOn() external view {
        DeployDeclaration memory d = partlyRecordedDeclarationWith(
            suiteOf(
                bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
            ),
            PER_NETWORK_ADDRESS
        );
        DeploySuite[] memory suites = allSuites(d);
        address[][] memory siblings = siblingDeployments(d, suites);
        uint256 last = suites.length - 1;
        assertEq(suites[last].suite, PER_NETWORK_RELEASE);
        assertEq(suites[last].networks.length, 2);
        assertEq(siblings[last].length, 1);
        assertEq(siblings[last][0], PER_NETWORK_ADDRESS);
    }

    function testPerNetworkReleaseListingANetworkItRecordsNothingOnPasses() external view {
        checkEmbeddedDeploymentsAreDependencies(
            partlyRecordedDeclarationWith(
                suiteOf(
                    bytes.concat(
                        push(0, 32), pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP
                    ),
                    both()
                ),
                PER_NETWORK_ADDRESS
            )
        );
    }

    function externalPartlyRecordedRuntimeCodeCheck(EncodableDeploySuite memory encodedSuite) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        checkDependencyRuntimeCodeIsKnown(partlyRecordedDeclarationWith(suite, PER_NETWORK_ADDRESS));
    }

    function testDependencyOnAPartlyRecordedReleasesRecordedNetworkIsKnown() external view {
        this.externalPartlyRecordedRuntimeCodeCheck(
            LibEncodableDeploySuite.encodable(
                dependingOn(
                    PER_NETWORK_ADDRESS, perNetworkSuite(recording(PER_NETWORK_ADDRESS)).storedRuntimeCode.get()
                )
            )
        );
    }

    function testDependencyOnAnAddressAReleasesRecordsAddIsKnown() external {
        string memory root = "test/generated-snapshot/embedded-recorded-dependency";
        DeploySuite memory release = perNetworkSuite(recording(PER_NETWORK_ADDRESS));
        release.suite = PER_NETWORK_RELEASE;
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(release);
        mechanism.root = root;
        release.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] =
            MockNetworkDeploy({chainId: perNetworkChainId(1), data: "", deployedAddress: LATER_NETWORK_ADDRESS});
        LibMockNetworkRecord.write(vm, root, PER_NETWORK_RELEASE, recorded);
        DeployDeclaration memory d = perNetworkDeclarationWith(
            dependingOn(LATER_NETWORK_ADDRESS, release.storedRuntimeCode.get()), recording(PER_NETWORK_ADDRESS)
        );
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = release;
        LibRainDeployDeclaration.addReleased(d, released);

        checkDependencyRuntimeCodeIsKnown(d);
        DeploySuite[] memory suites = allSuites(d);
        address[][] memory siblings = siblingDeployments(d, suites);
        uint256 last = suites.length - 1;
        assertEq(suites[last].suite, PER_NETWORK_RELEASE);
        assertEq(siblings[last].length, 2);
        assertEq(siblings[last][0], PER_NETWORK_ADDRESS);
        assertEq(siblings[last][1], LATER_NETWORK_ADDRESS);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
    }

    function testZeroDependencyIsUnknownBesideANetworkAReleaseRecordsNothingOn() external {
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, SUITE, address(0)));
        this.externalPartlyRecordedRuntimeCodeCheck(LibEncodableDeploySuite.encodable(dependingOn(address(0), "")));
    }

    function externalCheckOver(EncodableDeploySuite memory encodedSuite, string[] memory networks) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        d.networks = networks;
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function testDeclarationWithoutNetworksIsRefused() external {
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        this.externalCheckOver(
            LibEncodableDeploySuite.encodable(
                suiteOf(
                    bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
                )
            ),
            new string[](0)
        );
    }

    function testDeclarationNamingAnUncataloguedNetworkIsRefused() external {
        string[] memory networks = new string[](1);
        networks[0] = "not-a-network";
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NetworkNotInCatalogue.selector, "not-a-network"));
        this.externalCheckOver(
            LibEncodableDeploySuite.encodable(
                suiteOf(
                    bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), both()
                )
            ),
            networks
        );
    }

    function testZeroRecordedAddressIsRefused() external {
        bytes memory creationCode =
            bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP);
        vm.expectRevert(abi.encodeWithSelector(ZeroRecordedAddress.selector, PER_NETWORK, perNetworkChainId(0)));
        this.externalPerNetworkCheck(
            LibEncodableDeploySuite.encodable(suiteOf(creationCode, both())), recording(address(0))
        );
    }

    function testZeroRecordedAddressOnALaterNetworkIsRefused() external {
        bytes memory creationCode =
            bytes.concat(pushAddress(MOCK_DEPLOYABLE_ADDRESS), pushAddress(MOCK_EXTERNAL_ADDRESS), STOP);
        vm.expectRevert(abi.encodeWithSelector(ZeroRecordedAddress.selector, PER_NETWORK, perNetworkChainId(1)));
        this.externalPerNetworkCheck(
            LibEncodableDeploySuite.encodable(suiteOf(creationCode, both())), recording(PER_NETWORK_ADDRESS, address(0))
        );
    }

    function dependingOn(address dependency, bytes memory runtimeCode) internal pure returns (DeploySuite memory) {
        return suiteOf(STOP, only(DeployDependency({deployedAddress: dependency, codeHash: keccak256(runtimeCode)})));
    }

    function externalPerNetworkRuntimeCodeCheck(EncodableDeploySuite memory encodedSuite, address[] memory recorded)
        external
        view
    {
        DeploySuite memory suite = encodedSuite.lazy();
        checkDependencyRuntimeCodeIsKnown(perNetworkDeclarationWith(suite, recorded));
    }

    function testPerNetworkSiblingDependencyWithItsRuntimeCodeIsKnown() external view {
        address[] memory recorded = recording(PER_NETWORK_ADDRESS);
        checkDependencyRuntimeCodeIsKnown(
            perNetworkDeclarationWith(
                dependingOn(PER_NETWORK_ADDRESS, perNetworkSuite(recorded).storedRuntimeCode.get()), recorded
            )
        );
    }

    function testPerNetworkSiblingDependencyOnALaterNetworkWithItsRuntimeCodeIsKnown() external view {
        address[] memory recorded = recording(PER_NETWORK_ADDRESS, LATER_NETWORK_ADDRESS);
        checkDependencyRuntimeCodeIsKnown(
            perNetworkDeclarationWith(
                dependingOn(LATER_NETWORK_ADDRESS, perNetworkSuite(recorded).storedRuntimeCode.get()), recorded
            )
        );
    }

    function checkPerNetworkRuntimeCodeMismatch(address dependency, address[] memory recorded) internal {
        bytes32 expected = perNetworkSuite(recorded).storedBytecodeHash;
        assertTrue(keccak256(STOP) != expected);
        vm.expectRevert(
            abi.encodeWithSelector(DependencyRuntimeCodeMismatch.selector, SUITE, dependency, keccak256(STOP), expected)
        );
        this.externalPerNetworkRuntimeCodeCheck(
            LibEncodableDeploySuite.encodable(dependingOn(dependency, STOP)), recorded
        );
    }

    function testPerNetworkSiblingDependencyWithOtherRuntimeCodeMismatches() external {
        checkPerNetworkRuntimeCodeMismatch(PER_NETWORK_ADDRESS, recording(PER_NETWORK_ADDRESS));
    }

    function testPerNetworkSiblingDependencyOnALaterNetworkWithOtherRuntimeCodeMismatches() external {
        checkPerNetworkRuntimeCodeMismatch(LATER_NETWORK_ADDRESS, recording(PER_NETWORK_ADDRESS, LATER_NETWORK_ADDRESS));
    }

    function externalRuntimeCodeCheckAmong(
        EncodableDeploySuite memory encodedSuite,
        EncodableExternalDeployment[] memory encodedExternals
    ) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        d.externalDeployments = LibEncodableDeploySuite.lazy(encodedExternals);
        checkDependencyRuntimeCodeIsKnown(d);
    }

    function externalRuntimeCodeCheckWithRelease(
        EncodableDeploySuite memory encodedSuite,
        EncodableDeploySuite memory encodedRelease
    ) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeploySuite memory release = encodedRelease.lazy();
        DeployDeclaration memory d = declarationWith(suite);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = release;
        LibRainDeployDeclaration.addReleased(d, released);
        checkDependencyRuntimeCodeIsKnown(d);
    }

    function testDependencyAtASiblingAndAnExternalIsHeldToTheExternalsHash() external {
        bytes memory code = type(MockDeployable).runtimeCode;
        ExternalDeployment[] memory externals = new ExternalDeployment[](1);
        externals[0] = ExternalDeployment({
            deployedAddress: MOCK_DEPLOYABLE_ADDRESS, codeHash: keccak256(STOP), runtimeCode: LibLazyBytes.inlined(STOP)
        });
        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector, SUITE, MOCK_DEPLOYABLE_ADDRESS, keccak256(code), keccak256(STOP)
            )
        );
        this.externalRuntimeCodeCheckAmong(
            LibEncodableDeploySuite.encodable(dependingOn(MOCK_DEPLOYABLE_ADDRESS, code)),
            LibEncodableDeploySuite.encodable(externals)
        );
    }

    function testDependencyAtTwoSuitesIsHeldToEachSuitesHash() external {
        bytes memory code = type(MockDeployable).runtimeCode;
        DeploySuite memory release = leafSuite("mock-deployable@0_0_1");
        release.storedBytecodeHash = keccak256(STOP);

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector, SUITE, MOCK_DEPLOYABLE_ADDRESS, keccak256(code), keccak256(STOP)
            )
        );
        this.externalRuntimeCodeCheckWithRelease(
            LibEncodableDeploySuite.encodable(dependingOn(MOCK_DEPLOYABLE_ADDRESS, code)),
            LibEncodableDeploySuite.encodable(release)
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector, SUITE, MOCK_DEPLOYABLE_ADDRESS, keccak256(STOP), keccak256(code)
            )
        );
        this.externalRuntimeCodeCheckWithRelease(
            LibEncodableDeploySuite.encodable(dependingOn(MOCK_DEPLOYABLE_ADDRESS, STOP)),
            LibEncodableDeploySuite.encodable(release)
        );
    }

    function testZeroDependencyRuntimeCodeIsUnknown() external {
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, SUITE, address(0)));
        this.externalRuntimeCodeCheckAmong(
            LibEncodableDeploySuite.encodable(dependingOn(address(0), "")),
            LibEncodableDeploySuite.encodable(reachingExternalDeployments())
        );
    }

    function testRuntimeCodeCheckRefusesAZeroRecordedAddress() external {
        vm.expectRevert(abi.encodeWithSelector(ZeroRecordedAddress.selector, PER_NETWORK, perNetworkChainId(0)));
        this.externalPerNetworkRuntimeCodeCheck(
            LibEncodableDeploySuite.encodable(dependingOn(address(0), "")), recording(address(0))
        );
    }

    string constant NETWORK_DATA_SUITE = "mock-network-data";

    function networkDataNetwork(uint256 index) internal pure returns (string memory) {
        return LibMockCreate2Mechanism.networkName(perNetworkChainId(index));
    }

    function onNetworkDataNetworks(bool first, bool second) internal pure returns (string[] memory) {
        string[] memory networks = new string[]((first ? 1 : 0) + (second ? 1 : 0));
        if (first) {
            networks[0] = networkDataNetwork(0);
        }
        if (second) {
            networks[networks.length - 1] = networkDataNetwork(1);
        }
        return networks;
    }

    /// `NETWORK_DATA_SUITE` through `factory`, recorded on the first two networks, `data[i]` its data on the `i`th,
    /// listed on `listed` networks, declaring the external on `dependencyNetworks`.
    function networkDataSuite(
        address factory,
        bytes memory creationCode,
        bytes[2] memory data,
        uint256 listed,
        string[] memory dependencyNetworks
    ) internal pure returns (DeploySuite memory) {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](2);
        for (uint256 i = 0; i < 2; i++) {
            networks[i] = LibMockCreate2Mechanism.network(
                factory, MOCK_CREATE2_SALT, creationCode, perNetworkChainId(i), data[i]
            );
        }
        NetworkDependency[] memory dependencies = new NetworkDependency[](1);
        dependencies[0] = NetworkDependency({networks: dependencyNetworks, dependency: externalDependency()});
        DeploySuite memory suite = suiteOf(creationCode, new DeployDependency[](0));
        suite.suite = NETWORK_DATA_SUITE;
        suite.networks = new string[](listed);
        for (uint256 i = 0; i < listed; i++) {
            suite.networks[i] = networkDataNetwork(i);
        }
        suite.storedDeployedAddress = address(0);
        suite.dependencies = LibLazyBytes.inlined(dependencies);
        suite.mechanismData = LibLazyBytes.inlined(
            LibMockCreate2Mechanism.encode(
                MockCreate2Mechanism({
                    factory: factory, salt: MOCK_CREATE2_SALT, perNetwork: true, networks: networks, root: ""
                })
            )
        );
        return suite;
    }

    /// `NETWORK_DATA_SUITE` on the first two networks, its data holding `MOCK_EXTERNAL_ADDRESS` on the first alone.
    function externalInFirstNetworkData(bytes memory creationCode, string[] memory dependencyNetworks)
        internal
        pure
        returns (DeploySuite memory)
    {
        return networkDataSuite(
            MOCK_CREATE2_FACTORY, creationCode, [abi.encode(MOCK_EXTERNAL_ADDRESS), bytes("")], 2, dependencyNetworks
        );
    }

    /// `NETWORK_DATA_SUITE` through `MOCK_EXTERNAL_ADDRESS` as its factory, recorded on the first two networks and
    /// listed on three.
    function externalFactory(string[] memory dependencyNetworks) internal pure returns (DeploySuite memory) {
        return networkDataSuite(MOCK_EXTERNAL_ADDRESS, STOP, [bytes(hex"01"), bytes(hex"02")], 3, dependencyNetworks);
    }

    function checkNetworkDataUndeclared(DeploySuite memory suite) internal {
        vm.expectRevert(
            abi.encodeWithSelector(UndeclaredDependency.selector, NETWORK_DATA_SUITE, MOCK_EXTERNAL_ADDRESS)
        );
        this.externalMockCreate2Check(LibEncodableDeploySuite.encodable(suite));
    }

    function testAddressInOneNetworksDataNeedsDeclaringThereAlone() external view {
        this.externalMockCreate2Check(
            LibEncodableDeploySuite.encodable(externalInFirstNetworkData(STOP, onNetworkDataNetworks(true, false)))
        );
        this.externalMockCreate2Check(
            LibEncodableDeploySuite.encodable(externalInFirstNetworkData(STOP, onNetworkDataNetworks(true, true)))
        );
    }

    function testAddressInOneNetworksDataDeclaredOnlyElsewhereIsUndeclared() external {
        checkNetworkDataUndeclared(externalInFirstNetworkData(STOP, onNetworkDataNetworks(false, false)));
        checkNetworkDataUndeclared(externalInFirstNetworkData(STOP, onNetworkDataNetworks(false, true)));
    }

    function testCreationCodeConstantMustBeDeclaredOnEveryNetwork() external {
        bytes memory creationCode = bytes.concat(pushAddress(MOCK_EXTERNAL_ADDRESS), STOP);
        checkNetworkDataUndeclared(externalInFirstNetworkData(creationCode, onNetworkDataNetworks(true, false)));
        checkNetworkDataUndeclared(externalInFirstNetworkData(creationCode, onNetworkDataNetworks(false, true)));
        this.externalMockCreate2Check(
            LibEncodableDeploySuite.encodable(
                externalInFirstNetworkData(creationCode, onNetworkDataNetworks(true, true))
            )
        );
    }

    function testFactoryMustBeDeclaredOnEveryRecordedNetwork() external {
        checkNetworkDataUndeclared(externalFactory(onNetworkDataNetworks(true, false)));
        checkNetworkDataUndeclared(externalFactory(onNetworkDataNetworks(false, true)));
        this.externalMockCreate2Check(
            LibEncodableDeploySuite.encodable(externalFactory(onNetworkDataNetworks(true, true)))
        );
    }

    function externalCheckWithoutNetworks(EncodableDeploySuite memory encodedSuite) external view {
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = mockCreate2DeclarationWith(suite);
        d.released[1].networks = new string[](0);
        checkEmbeddedDeploymentsAreDependencies(d);
    }

    function testSuiteWithoutNetworksReferencesNothing() external view {
        DeploySuite memory suite =
            suiteOf(bytes.concat(pushAddress(MOCK_EXTERNAL_ADDRESS), STOP), new DeployDependency[](0));
        suite.mechanismData = LibLazyBytes.inlined(mechanismNaming(MOCK_EXTERNAL_ADDRESS));
        this.externalCheckWithoutNetworks(LibEncodableDeploySuite.encodable(suite));
    }
}
