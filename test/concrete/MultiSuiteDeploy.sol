// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {RainDeployBroadcast} from "../../src/abstract/RainDeployBroadcast.sol";
import {
    NetworkDependency,
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployable} from "./MockDeployable.sol";
import {MockDeployableV2} from "./MockDeployableV2.sol";

/// @title MultiSuiteDeploy
/// @notice A declaration carrying two deployable suites, where every other
/// fixture carries one.
///
/// One suite is what a dispatch broadcasts, and a declaration with a single
/// entry cannot tell that apart from a broadcast of everything declared: both
/// put the same one contract on chain. Here the entry `DEPLOYMENT_SUITE` does
/// NOT name is a second contract, at its own permanent `CREATE2` address, that
/// a run reaching it would deploy to every network the dispatch targets.
///
/// Both suites are anchored to their own source and record pins their own
/// creation code derives, so nothing about either is stale: the difference a
/// run can show is which of them it deployed, and nothing else.
///
/// One network, and the selected suite is keyed release `0_0_2` of `second-address` for
/// the reason `StalePinDeploy` gives.
contract MultiSuiteDeploy is RainDeployBroadcast {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        LibRainDeployDeclaration.setNetworks(d, networks);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployDeclaration.addReleased(d, declaredReleased());
        LibRainDeployDeclaration.addReleased(d, moreReleased());
        return d;
    }

    function declaredReleased() internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = new DeploySuite[](0);
        return suites;
    }

    function moreReleased() internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory more = new DeploySuite[](2);
        more[0] = DeploySuite({
            networks: new string[](0),
            suite: "second-address@0_0_2",
            creationCode: LibLazyBytes.inlined(type(MockDeployableV2).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode),
            storedBytecodeHash: keccak256(type(MockDeployableV2).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployableV2).runtimeCode),
            artifactPath: "test/concrete/MockDeployableV2.sol:MockDeployableV2",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
        more[1] = DeploySuite({
            networks: new string[](0),
            suite: "unselected@0_0_1",
            creationCode: LibLazyBytes.inlined(type(MockDeployable).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode),
            storedBytecodeHash: keccak256(type(MockDeployable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode),
            artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
        return more;
    }
}
