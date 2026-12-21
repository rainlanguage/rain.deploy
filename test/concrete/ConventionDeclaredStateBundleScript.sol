// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Resource, SafetyRule} from "../../src/interface/IResourceKind.sol";
import {DeclaredStateBundleScript} from "../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredState, ReleasedRecordRef} from "../../src/lib/LibDeclaredState.sol";

/// A `DeclaredStateBundleScript` that overrides only `declaredState()`.
contract ConventionDeclaredStateBundleScript is DeclaredStateBundleScript {
    Safe internal sSafe;
    bytes internal sResources;
    bytes internal sSafetyRules;

    constructor(Safe bundleSafe) {
        sSafe = bundleSafe;
        sResources = abi.encode(new Resource[](0));
        sSafetyRules = abi.encode(new SafetyRule[](0));
    }

    function setResources(Resource[] memory resources) external {
        sResources = abi.encode(resources);
    }

    function setSafetyRules(SafetyRule[] memory rules) external {
        sSafetyRules = abi.encode(rules);
    }

    function declaredState() internal view override returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid,
            rootSafe: address(sSafe),
            releasedRecords: new ReleasedRecordRef[](0),
            safetyRules: abi.decode(sSafetyRules, (SafetyRule[])),
            resources: abi.decode(sResources, (Resource[]))
        });
    }

    function exposedArtifactPath() external view returns (string memory) {
        return artifactPath();
    }

    function exposedRecordPath() external view returns (string memory) {
        return recordPath();
    }

    function exposedBundleName() external pure returns (string memory) {
        return bundleName();
    }
}
