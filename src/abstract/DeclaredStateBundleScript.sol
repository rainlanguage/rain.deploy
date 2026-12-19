// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../lib/LibDeclaredState.sol";
import {DeclaredStateBundle, LibDeclaredStateBundle} from "../lib/LibDeclaredStateBundle.sol";
import {SafeTx} from "../lib/LibSafeTx.sol";
import {LibPreStateCheckerDeploy} from "../generated/LibPreStateCheckerDeploy.sol";
import {SafeQueueBundleScript} from "./SafeQueueBundleScript.sol";

abstract contract DeclaredStateBundleScript is SafeQueueBundleScript {
    error ReplanNotEmpty(uint256 calls);

    function declaredState() internal view virtual returns (DeclaredState memory);

    function migrationNamespace() internal pure virtual returns (bytes32) {
        return keccak256("rain.deploy.declared-state");
    }

    function bundleDir() internal pure virtual returns (string memory) {
        return "out";
    }

    function round() internal pure virtual returns (string memory) {
        return "declared-state";
    }

    function safe() internal view override returns (Safe) {
        return Safe(payable(declaredState().rootSafe));
    }

    function preflight() internal view override {}

    function authorBundle() internal view override returns (SafeTx[] memory) {
        if (LibDeclaredState.plan(vm, declaredState()).calls.length == 0) return new SafeTx[](0);
        return declaredBundle().txs;
    }

    function bundleDescriptions() internal view override returns (string[] memory) {
        return declaredBundle().descriptions;
    }

    function bundleRecord(bytes32 bundleSafeTxHash, uint256 nonce) internal view override returns (string memory) {
        return LibDeclaredStateBundle.recordJson(vm, declaredBundle(), bundleSafeTxHash, nonce);
    }

    function assertPostState() internal view override {
        DeclaredStatePlan memory replanned = LibDeclaredState.plan(vm, declaredState());
        if (replanned.calls.length != 0) revert ReplanNotEmpty(replanned.calls.length);
    }

    function artifactPath() internal view override returns (string memory) {
        return string.concat(pathBase(), ".json");
    }

    function recordPath() internal view override returns (string memory) {
        return string.concat(pathBase(), ".record.json");
    }

    function bundleName() internal pure override returns (string memory) {
        return round();
    }

    function pathBase() internal view returns (string memory) {
        return string.concat(bundleDir(), "/", vm.toString(declaredState().chainId), "-", round());
    }

    function declaredBundle() internal view returns (DeclaredStateBundle memory) {
        DeclaredState memory state = declaredState();
        return LibDeclaredStateBundle.build(
            LibDeclaredState.plan(vm, state),
            LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
            state.rootSafe,
            migrationNamespace(),
            keccak256(bytes(LibDeclaredState.expectedStateJson(state))),
            block.number
        );
    }
}
