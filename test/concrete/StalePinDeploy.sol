// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {RainDeployBroadcast} from "../../src/abstract/RainDeployBroadcast.sol";
import {
    NetworkDependency,
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {MockDeployableV2} from "./MockDeployableV2.sol";

/// @dev The address the suite records, which its own creation code does not
/// derive.
address constant STALE_PIN_ADDRESS = address(0xdead);

/// @title StalePinDeploy
/// @notice A deploy script whose suite records an address its creation code
/// does not derive: the snapshot whose pins went stale while its recorded bytes
/// stayed current.
///
/// The source anchor has nothing to say about it — the recorded creation code IS
/// the source — so this reaches `deployAndBroadcast` carrying a pin that
/// describes nothing, which is the state the pre-fork address comparison exists
/// for.
///
/// Keyed release `0_0_2` of `second-address` so it answers to the `DEPLOYMENT_SUITE` the
/// broadcast test has already set: that variable is process-wide and forge runs
/// tests concurrently, so every write to it stays inside the one test that owns
/// it.
contract StalePinDeploy is RainDeployBroadcast {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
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
        DeploySuite[] memory more = new DeploySuite[](1);
        more[0] = DeploySuite({
            networks: new string[](0),
            suite: "second-address@0_0_2",
            creationCode: LibLazyBytes.inlined(type(MockDeployableV2).creationCode),
            storedDeployedAddress: STALE_PIN_ADDRESS,
            storedBytecodeHash: keccak256(type(MockDeployableV2).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployableV2).runtimeCode),
            artifactPath: "test/concrete/MockDeployableV2.sol:MockDeployableV2",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
        return more;
    }
}
