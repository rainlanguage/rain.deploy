// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {
    DeployDeclaration,
    DeploySuite,
    DeployStepAddressMismatch,
    NoExpectedBytecodeHash
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {DerivedDeploy, NoDerivedDeployment, NotDerivedOnChain} from "../../../src/abstract/RainDeployVerifyBase.sol";
import {
    RainDeployVerifySnapshotBase,
    StoredCodeHashMismatch
} from "../../../src/abstract/RainDeployVerifySnapshotBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {MockImmutableBeaconBound} from "../../concrete/MockImmutableBeaconBound.sol";
import {PER_CHAIN_CODE_SUITE, PerChainCodeDeploySuites} from "../../abstract/PerChainCodeDeploySuites.sol";

/// @title RainDeployVerifySnapshotBasePerChainCodeTest
/// @notice A suite whose deploy step data and runtime code differ per chain, derived and held to each chain's own
/// expected code hash.
contract RainDeployVerifySnapshotBasePerChainCodeTest is PerChainCodeDeploySuites, RainDeployVerifySnapshotBase {
    function setUp() external {
        this.bindPerChainCode();
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibMockCreate2Mechanism.extend(d);
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = perChainCodeSuite(perChainCodeChainIds());
        LibRainDeployDeclaration.addReleased(d, suites);
        return d;
    }

    function deployStepData(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes memory)
    {
        return isPerChainCode(suite) ? perChainDeployStepData(suite, chainId) : super.deployStepData(d, suite, chainId);
    }

    function deployedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (address)
    {
        return
            isPerChainCode(suite) ? perChainDeployedAddress(suite, chainId) : super.deployedAddress(d, suite, chainId);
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

    function externalDeriveDeployment(EncodableDeploySuite memory encodedSuite)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return deriveDeployment(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function externalDerivedBytecodeHash(DerivedDeploy memory derived, uint256 chainId)
        external
        pure
        returns (bytes32)
    {
        return LibRainDeploy.derivedBytecodeHash(derived, chainId);
    }

    function externalCheckInternallyConsistent(EncodableDeploySuite memory encodedSuite) external {
        DeploySuite memory suite = encodedSuite.lazy();
        checkInternallyConsistent(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function externalExpectedBytecodeHash(EncodableDeploySuite memory encodedSuite, uint256 chainId)
        external
        view
        returns (bytes32)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        return expectedBytecodeHash(declaration(), suite, chainId);
    }

    function perChainSuite() internal view returns (DeploySuite memory) {
        return perChainCodeSuite(perChainCodeChainIds());
    }

    /// The code `new` leaves for `chainId`'s beacon.
    function newCodeHash(uint256 chainId) internal returns (bytes32) {
        return address(new MockImmutableBeaconBound(perChainBeacon(chainId))).codehash;
    }

    /// Each chain derives at the address its own data lands at, with the code its own beacon gives, none of which is
    /// the stored code or another chain's.
    function testDerivesEachChainsOwnAddressAndCode() external {
        uint256[] memory chainIds = perChainCodeChainIds();
        DerivedDeploy memory derived = this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(perChainSuite()));

        assertEq(derived.chainIds, chainIds);
        assertEq(derived.deployedAddresses.length, chainIds.length);
        assertEq(derived.bytecodeHashes.length, chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            bytes32 expected = newCodeHash(chainIds[i]);
            assertEq(
                derived.deployedAddresses[i],
                LibMockCreate2Mechanism.create2Address(
                    LibMockCreate2Mechanism.decode(perChainSuite()).factory,
                    LibMockCreate2Mechanism.salt(perChainSuite(), chainIds[i]),
                    abi.encodePacked(
                        type(MockImmutableBeaconBound).creationCode, abi.encode(perChainBeacon(chainIds[i]))
                    )
                )
            );
            assertEq(derived.bytecodeHashes[i], expected);
            assertEq(this.externalDerivedBytecodeHash(derived, chainIds[i]), expected);
            assertNotEq(expected, perChainSuite().storedBytecodeHash);
            for (uint256 j = 0; j < i; j++) {
                assertNotEq(derived.bytecodeHashes[i], derived.bytecodeHashes[j]);
                assertNotEq(derived.deployedAddresses[i], derived.deployedAddresses[j]);
            }
            assertEq(derived.deployedAddresses[i].code.length, 0, "the local deploy survived the derivation");
        }
    }

    /// Every chain held to its own expected code hash is consistent.
    function testInternallyConsistentOnEveryChain() external {
        this.externalCheckInternallyConsistent(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// The declaration's suite passes the group's own test.
    function testDeclaredPerChainCodeSuiteIsInternallyConsistent() external {
        this.testSnapshotInternallyConsistent();
    }

    /// A chain expecting another chain's code is refused, naming its expectation and the code its own data derives.
    /// @param a The chain whose code is expected.
    /// @param b The chain expecting it.
    function testRefusesAChainExpectingAnotherChainsCode(uint256 a, uint256 b) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        b = bound(b, 0, chainIds.length - 1);
        vm.assume(a != b);
        bytes32 other = newCodeHash(chainIds[a]);
        this.setExpectedBytecodeHash(chainIds[b], other);

        vm.expectRevert(
            abi.encodeWithSelector(
                StoredCodeHashMismatch.selector, PER_CHAIN_CODE_SUITE, other, newCodeHash(chainIds[b])
            )
        );
        this.externalCheckInternallyConsistent(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// A chain with no expected code hash is refused rather than compared against zero.
    /// @param index The chain with none.
    function testRefusesAChainWithNoExpectedCodeHash(uint256 index) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        index = bound(index, 0, chainIds.length - 1);
        this.setExpectedBytecodeHash(chainIds[index], bytes32(0));

        vm.expectRevert(abi.encodeWithSelector(NoExpectedBytecodeHash.selector, PER_CHAIN_CODE_SUITE, chainIds[index]));
        this.externalCheckInternallyConsistent(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// A chain whose `deployedAddress` is not where its data lands is refused naming both.
    /// @param index The misdeclared chain.
    function testRefusesADeployedAddressTheChainsDataDoesNotLandAt(uint256 index) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        index = bound(index, 0, chainIds.length - 1);
        address misdeclared = address(0xdead);
        address landing = perChainLandingAddress(perChainSuite(), chainIds[index]);
        this.setMisdeclaredAddress(chainIds[index], misdeclared);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeployStepAddressMismatch.selector, PER_CHAIN_CODE_SUITE, chainIds[index], misdeclared, landing
            )
        );
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// A recorded chain whose `deployedAddress` answers `address(0)` is refused, not skipped.
    /// @param index The chain answering `address(0)`.
    function testRefusesARecordedChainWhoseDeployedAddressIsZero(uint256 index) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        index = bound(index, 0, chainIds.length - 1);
        address landing = perChainLandingAddress(perChainSuite(), chainIds[index]);
        this.setUndeployed(chainIds[index]);

        vm.expectRevert(
            abi.encodeWithSelector(
                DeployStepAddressMismatch.selector, PER_CHAIN_CODE_SUITE, chainIds[index], address(0), landing
            )
        );
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// A chain among the suite's networks that its mechanism records nothing on is never addressed: it derives no
    /// code, asking for its code refuses, and every other chain derives its own.
    /// @param index The unrecorded chain.
    function testDerivesNothingOnAChainItRecordsNothingOn(uint256 index) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        index = bound(index, 0, chainIds.length - 1);
        this.setUnrecorded(chainIds[index]);
        DerivedDeploy memory derived = this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(perChainSuite()));

        assertEq(derived.chainIds, chainIds);
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (i == index) {
                assertEq(derived.deployedAddresses[i], address(0));
                assertEq(derived.bytecodeHashes[i], bytes32(0));
            } else {
                assertEq(derived.deployedAddresses[i], perChainLandingAddress(perChainSuite(), chainIds[i]));
                assertEq(derived.bytecodeHashes[i], newCodeHash(chainIds[i]));
            }
        }
        this.externalCheckInternallyConsistent(LibEncodableDeploySuite.encodable(perChainSuite()));
        vm.expectRevert(abi.encodeWithSelector(NotDerivedOnChain.selector, PER_CHAIN_CODE_SUITE, chainIds[index]));
        this.externalDerivedBytecodeHash(derived, chainIds[index]);
    }

    /// A suite its mechanism records on no chain derives nothing.
    function testRefusesASuiteRecordedOnNoChain() external {
        uint256[] memory chainIds = perChainCodeChainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            this.setUnrecorded(chainIds[i]);
        }

        vm.expectRevert(abi.encodeWithSelector(NoDerivedDeployment.selector, PER_CHAIN_CODE_SUITE));
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(perChainSuite()));
    }

    /// A suite that does not override expects its stored code hash on every chain.
    /// @param chainId Any chain.
    function testSingleHashSuiteExpectsItsStoredHashOnEveryChain(uint256 chainId) external view {
        DeploySuite memory release = mockRelease();
        assertEq(
            this.externalExpectedBytecodeHash(LibEncodableDeploySuite.encodable(release), chainId),
            release.storedBytecodeHash
        );
    }

    /// A single-hash suite with no stored code hash is refused on its first chain.
    function testRefusesASingleHashSuiteWithNoStoredHash() external {
        DeploySuite memory release = mockRelease();
        release.storedBytecodeHash = bytes32(0);

        vm.expectRevert(abi.encodeWithSelector(NoExpectedBytecodeHash.selector, release.suite, uint256(42161)));
        this.externalCheckInternallyConsistent(LibEncodableDeploySuite.encodable(release));
    }
}
