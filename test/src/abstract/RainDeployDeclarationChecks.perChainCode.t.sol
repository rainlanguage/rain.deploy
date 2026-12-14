// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    NetworkDependency,
    NoExpectedBytecodeHash
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {
    DependencyRuntimeCodeMismatch,
    RainDeployDeclarationChecks
} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibMockCreate2Mechanism, MockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {MockImmutableBeaconBound} from "../../concrete/MockImmutableBeaconBound.sol";
import {PER_CHAIN_CODE_SUITE, PerChainCodeDeploySuites} from "../../abstract/PerChainCodeDeploySuites.sol";

/// @title RainDeployDeclarationChecksPerChainCodeTest
/// @notice A dependency on a sibling whose runtime code differs per chain is held to the code that sibling is
/// expected to have on the chain it is recorded at the dependency's address.
contract RainDeployDeclarationChecksPerChainCodeTest is PerChainCodeDeploySuites, RainDeployDeclarationChecks {
    string constant DEPENDENT_SUITE = "per-chain-code-dependent";

    function setUp() external {
        this.bindPerChainCode();
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        return declarationWith(new DeployDependency[](0));
    }

    function declarationWith(DeployDependency[] memory dependencies) internal view returns (DeployDeclaration memory) {
        return declarationWith(
            perChainCodeSuite(perChainCodeChainIds()), LibRainDeploy.onNetworks(dependencies, perChainCodeNetworks())
        );
    }

    function declarationWith(DeploySuite memory sibling, NetworkDependency[] memory dependencies)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perChainCodeNetworks());
        LibMockCreate2Mechanism.extend(d);
        DeploySuite memory dependent = mockSingleSuite(DEPENDENT_SUITE);
        dependent.dependencies = LibLazyBytes.inlined(dependencies);
        DeploySuite[] memory released = new DeploySuite[](2);
        released[0] = sibling;
        released[1] = dependent;
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes32)
    {
        return isPerChainCode(suite)
            ? perChainExpectedBytecodeHash(chainId)
            : super.expectedBytecodeHash(d, suite, chainId);
    }

    function externalCheckDependingOn(address dependency, bytes memory runtimeCode) external view {
        DeployDependency[] memory dependencies = new DeployDependency[](1);
        dependencies[0] = DeployDependency({deployedAddress: dependency, codeHash: keccak256(runtimeCode)});
        checkDependencyRuntimeCodeIsKnown(declarationWith(dependencies));
    }

    /// Where `chainId`'s data lands.
    function landing(uint256 chainId) internal view returns (address) {
        return perChainLandingAddress(perChainCodeSuite(perChainCodeChainIds()), chainId);
    }

    /// The runtime code `new` leaves for `chainId`'s beacon.
    function newCode(uint256 chainId) internal returns (bytes memory) {
        return address(new MockImmutableBeaconBound(perChainBeacon(chainId))).code;
    }

    /// A dependency on a chain's address declaring that chain's own code passes, though it is not the stored code.
    /// @param a The chain depended on.
    function testAcceptsADependencyDeclaringItsChainsOwnCode(uint256 a) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        bytes memory code = newCode(chainIds[a]);
        assertNotEq(keccak256(code), perChainCodeSuite(chainIds).storedBytecodeHash);

        this.externalCheckDependingOn(landing(chainIds[a]), code);
    }

    /// A dependency on a chain's address declaring another chain's code is refused, naming the code expected there.
    /// @param a The chain depended on.
    /// @param b The chain whose code is declared.
    function testRefusesADependencyDeclaringAnotherChainsCode(uint256 a, uint256 b) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        b = bound(b, 0, chainIds.length - 1);
        vm.assume(a != b);
        address dependency = landing(chainIds[a]);
        bytes memory other = newCode(chainIds[b]);

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                DEPENDENT_SUITE,
                dependency,
                keccak256(other),
                keccak256(newCode(chainIds[a]))
            )
        );
        this.externalCheckDependingOn(dependency, other);
    }

    /// A dependency on a chain's address declaring the stored code, which no chain's data deploys, is refused.
    /// @param a The chain depended on.
    function testRefusesADependencyDeclaringTheStoredCode(uint256 a) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        address dependency = landing(chainIds[a]);
        bytes memory stored = perChainCodeSuite(chainIds).storedRuntimeCode.get();

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                DEPENDENT_SUITE,
                dependency,
                keccak256(stored),
                keccak256(newCode(chainIds[a]))
            )
        );
        this.externalCheckDependingOn(dependency, stored);
    }

    /// A dependency on a chain's address where the sibling has no expected code hash is refused rather than compared
    /// against zero.
    /// @param a The chain depended on.
    function testRefusesADependencyOnAChainWithNoExpectedCodeHash(uint256 a) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        bytes memory code = newCode(chainIds[a]);
        this.setExpectedBytecodeHash(chainIds[a], bytes32(0));

        vm.expectRevert(abi.encodeWithSelector(NoExpectedBytecodeHash.selector, PER_CHAIN_CODE_SUITE, chainIds[a]));
        this.externalCheckDependingOn(landing(chainIds[a]), code);
    }

    /// Only the chain recorded at the dependency's address is asked for its expected code hash: another chain with
    /// none does not refuse.
    /// @param a The chain depended on.
    /// @param b A chain with no expected code hash.
    function testAsksOnlyTheChainRecordedAtTheDependency(uint256 a, uint256 b) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        b = bound(b, 0, chainIds.length - 1);
        vm.assume(a != b);
        bytes memory code = newCode(chainIds[a]);
        this.setExpectedBytecodeHash(chainIds[b], bytes32(0));

        this.externalCheckDependingOn(landing(chainIds[a]), code);
    }

    /// `PER_CHAIN_CODE_SUITE` recorded at the first chain's landing on the first two chains, each expecting its own
    /// code there.
    function sharingTheFirstLanding() internal view returns (DeploySuite memory) {
        DeploySuite memory suite = perChainCodeSuite(perChainCodeChainIds());
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(suite);
        mechanism.networks[1].deployedAddress = mechanism.networks[0].deployedAddress;
        suite.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        return suite;
    }

    function externalCheckSharedLandingDependingOn(uint256 network, bytes memory runtimeCode) external view {
        string[] memory networks = new string[](1);
        networks[0] = perChainCodeNetworks()[network];
        NetworkDependency[] memory dependencies = new NetworkDependency[](1);
        dependencies[0] = NetworkDependency({
            networks: networks,
            dependency: DeployDependency({
                deployedAddress: landing(perChainCodeChainIds()[0]), codeHash: keccak256(runtimeCode)
            })
        });
        checkDependencyRuntimeCodeIsKnown(declarationWith(sharingTheFirstLanding(), dependencies));
    }

    function testAcceptsADependencyOnOneNetworkDeclaringThatNetworksCodeAtASharedAddress() external {
        uint256[] memory chainIds = perChainCodeChainIds();
        bytes memory first = newCode(chainIds[0]);
        bytes memory second = newCode(chainIds[1]);
        assertNotEq(keccak256(first), keccak256(second));

        this.externalCheckSharedLandingDependingOn(0, first);
        this.externalCheckSharedLandingDependingOn(1, second);
    }

    function testRefusesADependencyOnOneNetworkDeclaringAnotherNetworksCodeAtASharedAddress() external {
        uint256[] memory chainIds = perChainCodeChainIds();
        bytes memory first = newCode(chainIds[0]);
        bytes memory second = newCode(chainIds[1]);

        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                DEPENDENT_SUITE,
                landing(chainIds[0]),
                keccak256(second),
                keccak256(first)
            )
        );
        this.externalCheckSharedLandingDependingOn(0, second);
    }
}
