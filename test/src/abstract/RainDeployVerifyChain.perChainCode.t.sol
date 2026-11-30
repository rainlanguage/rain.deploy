// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployCandidate, DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "../../../src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockImmutableBeaconBound} from "../../concrete/MockImmutableBeaconBound.sol";
import {PerChainCodeDeploySuites} from "../../abstract/PerChainCodeDeploySuites.sol";

/// @title RainDeployVerifyChainPerChainCodeTest
/// @notice The chain group holds each network of a suite whose runtime code differs per chain to the code that
/// chain's own deploy step data derives.
contract RainDeployVerifyChainPerChainCodeTest is PerChainCodeDeploySuites, RainDeployVerifyChain {
    LocalForkVm internal sForkVm;

    function setUp() external {
        sForkVm = new LocalForkVm();
        this.bindPerChainCode();
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perChainCodeNetworks());
        LibMockCreate2Mechanism.extend(d);
        DeployCandidate[] memory candidates = new DeployCandidate[](1);
        candidates[0] = DeployCandidate({snapshot: perChainSuite(), unanchorableReason: ""});
        LibRainDeployDeclaration.addCandidates(d, candidates);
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

    function perChainSuite() internal view returns (DeploySuite memory) {
        return perChainCodeSuite(perChainCodeChainIds());
    }

    /// The runtime code `new` leaves for `chainId`'s beacon.
    function newCode(uint256 chainId) internal returns (bytes memory) {
        return address(new MockImmutableBeaconBound(perChainBeacon(chainId))).code;
    }

    /// Etches each chain's own code at the address its data lands at.
    function etchEachChainsOwnCode() internal {
        uint256[] memory chainIds = perChainCodeChainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.etch(perChainLandingAddress(perChainSuite(), chainIds[i]), newCode(chainIds[i]));
        }
    }

    function externalCheckOnEveryNetwork() external {
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = perChainSuite();
        checkDeployedOnNetworks(
            declaration(), Vm(address(sForkVm)), LibRainDeploy.declaredNetworkConfigs(perChainCodeNetworks()), suites
        );
    }

    /// Every network holding its own chain's code passes, though no two chains' code is the same.
    function testChecksEachNetworkAgainstItsOwnChainsCode() external {
        etchEachChainsOwnCode();
        this.externalCheckOnEveryNetwork();
    }

    /// A network holding another chain's code at its own address is refused, naming the code its own data derives.
    /// @param a The network holding the other chain's code.
    /// @param b The chain whose code it holds.
    function testRefusesANetworkHoldingAnotherChainsCode(uint256 a, uint256 b) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        b = bound(b, 0, chainIds.length - 1);
        vm.assume(a != b);
        etchEachChainsOwnCode();
        address held = perChainLandingAddress(perChainSuite(), chainIds[a]);
        bytes memory other = newCode(chainIds[b]);
        vm.etch(held, other);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                perChainCodeNetworks()[a],
                held,
                keccak256(newCode(chainIds[a])),
                keccak256(other)
            )
        );
        this.externalCheckOnEveryNetwork();
    }

    /// A network holding the stored code, which no chain's data deploys, is refused.
    /// @param a The network holding the stored code.
    function testRefusesANetworkHoldingTheStoredCode(uint256 a) external {
        uint256[] memory chainIds = perChainCodeChainIds();
        a = bound(a, 0, chainIds.length - 1);
        etchEachChainsOwnCode();
        address held = perChainLandingAddress(perChainSuite(), chainIds[a]);
        bytes memory stored = perChainSuite().storedRuntimeCode;
        vm.etch(held, stored);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                perChainCodeNetworks()[a],
                held,
                keccak256(newCode(chainIds[a])),
                keccak256(stored)
            )
        );
        this.externalCheckOnEveryNetwork();
    }
}
