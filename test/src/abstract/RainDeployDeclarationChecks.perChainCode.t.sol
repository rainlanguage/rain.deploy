// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    DeployCandidate,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    NoExpectedBytecodeHash
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {
    DependencyRuntimeCodeMismatch,
    RainDeployDeclarationChecks
} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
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

    function declarationWith(DeployDependency[] memory dependencies)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perChainCodeNetworks());
        LibMockCreate2Mechanism.extend(d);
        DeploySuite memory dependent = mockSingleSuite(DEPENDENT_SUITE);
        dependent.dependencies = dependencies;
        DeployCandidate[] memory candidates = new DeployCandidate[](2);
        candidates[0] = DeployCandidate({snapshot: perChainCodeSuite(perChainCodeChainIds()), unanchorableReason: ""});
        candidates[1] = DeployCandidate({snapshot: dependent, unanchorableReason: ""});
        LibRainDeployDeclaration.addCandidates(d, candidates);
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
        dependencies[0] = DeployDependency({deployedAddress: dependency, runtimeCode: runtimeCode});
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
        bytes memory stored = perChainCodeSuite(chainIds).storedRuntimeCode;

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
}
