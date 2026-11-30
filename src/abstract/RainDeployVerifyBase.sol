// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {
    DeployDeclaration,
    DeploySuite,
    DerivationSnapshotRevertFailed,
    RainDeploySuitesBase,
    ZoltuDerivationMismatch
} from "./RainDeploySuitesBase.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "../lib/LibRainDeployDeclaration.sol";

/// Thrown when a suite's mechanism derives no deployed address on any of the suite's `networks`, so there is no
/// code to take the suite's code hash from.
/// @param suite The suite derived.
error NoDerivedDeployment(string suite);

/// Thrown when a check asks for a suite's derived code on a chain its derivation has no code for.
/// @param suite The suite derived.
/// @param chainId The chain asked for.
error NotDerivedOnChain(string suite, uint256 chainId);

/// What a suite derives, by itself, through its own mechanism, on each of its `networks`.
struct DerivedDeploy {
    /// The suite the derivation came from.
    string suite;
    /// The chain id of each of the suite's `networks`, in order.
    uint256[] chainIds;
    /// The address the suite's mechanism deploys it to on each of its `networks`, in order. `address(0)` where a
    /// per-network mechanism records nothing on that network.
    address[] deployedAddresses;
    /// The code hash that chain's deploy step data leaves at that address, in order. `bytes32(0)` where the address
    /// is `address(0)`.
    bytes32[] bytecodeHashes;
}

/// @title RainDeployVerifyBase
/// @notice The derivation every deploy-verification group shares.
abstract contract RainDeployVerifyBase is RainDeploySuitesBase, Test {
    /// Derives where a suite's mechanism puts it on each of its `networks` and the code hash that chain's deploy step
    /// data leaves there, deployed under that chain id, from the suite alone.
    /// @param suite The suite to derive from.
    /// @return The addresses and code hashes the suite's mechanism produces.
    function deriveDeployment(DeployDeclaration memory d, DeploySuiteIndex memory index, DeploySuite memory suite)
        internal
        returns (DerivedDeploy memory)
    {
        uint256[] memory chainIds = suiteChainIds(suite);
        DerivedDeploy memory derived = DerivedDeploy({
            suite: suite.suite,
            chainIds: chainIds,
            deployedAddresses: new address[](chainIds.length),
            bytecodeHashes: new bytes32[](chainIds.length)
        });
        (bool[] memory recorded,) = recordedAddresses(d, suite);
        bool anyDerived = false;
        for (uint256 i = 0; i < chainIds.length; i++) {
            // Mechanisms refuse to address a network they record nothing on.
            if (!recorded[i]) {
                continue;
            }
            uint256 snapshotId = vm.snapshotState();
            vm.chainId(chainIds[i]);
            address deployed = deployStepDataLocally(d, index, vm, suite, chainIds[i], address(this));
            derived.deployedAddresses[i] = deployed;
            derived.bytecodeHashes[i] = deployed.codehash;
            anyDerived = true;
            // A failed revert is unrecoverable, not a warning to silence. The etch
            // and the nonce reset would survive into every later derivation, whose
            // results would then look entirely plausible while describing state
            // this call planted.
            if (!vm.revertToState(snapshotId)) {
                revert DerivationSnapshotRevertFailed(suite.suite, snapshotId);
            }
        }
        if (!anyDerived) {
            revert NoDerivedDeployment(suite.suite);
        }
        return derived;
    }

    /// @param derived A suite's derivation.
    /// @param chainId The chain.
    /// @return The code hash derived for the suite on `chainId`, refusing `NotDerivedOnChain` where there is none.
    function derivedBytecodeHash(DerivedDeploy memory derived, uint256 chainId) internal pure returns (bytes32) {
        for (uint256 i = 0; i < derived.chainIds.length; i++) {
            if (derived.chainIds[i] == chainId && derived.deployedAddresses[i] != address(0)) {
                return derived.bytecodeHashes[i];
            }
        }
        revert NotDerivedOnChain(derived.suite, chainId);
    }

    /// Derives every suite once, before anything forks. Callers that compare
    /// against chains need the derivation to have already happened on a local
    /// EVM, because on a fork the derived address is exactly the address the
    /// deployment under test occupies.
    /// @param suites The suites to derive.
    /// @return The derivation of each, positionally paired.
    function deriveDeployments(DeployDeclaration memory d, DeploySuite[] memory suites)
        internal
        returns (DerivedDeploy[] memory)
    {
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        DerivedDeploy[] memory derived = new DerivedDeploy[](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            derived[i] = deriveDeployment(d, index, suites[i]);
        }
        return derived;
    }
}
