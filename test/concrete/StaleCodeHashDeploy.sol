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
import {MockDeployableV2} from "./MockDeployableV2.sol";

/// @dev The code hash the suite records, which the code it deploys does not
/// produce.
bytes32 constant STALE_CODE_HASH = bytes32(uint256(0xdead));

/// @title StaleCodeHashDeploy
/// @notice A deploy script whose suite records a code hash that is neither
/// the hash of the runtime code it records nor the hash of what it puts on
/// chain: the second half of a stale snapshot, where `StalePinDeploy` is the
/// first.
///
/// Its address pin is correct, so it gets PAST the pre-fork address comparison
/// and deploys, and the post-deploy code hash check is what refuses it. That is
/// the only guard that reads the recorded hash at all, so a broadcast that
/// recomputed the hash from its own recorded runtime code instead of carrying
/// the recorded one would compare a value against itself and let this through.
///
/// One network, so the refusal is reached on the only fork rather than partway
/// down the default roster. Keyed release `0_0_2` of `second-address` for the reason
/// `StalePinDeploy` gives.
contract StaleCodeHashDeploy is RainDeployBroadcast {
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
        DeploySuite[] memory more = new DeploySuite[](1);
        more[0] = DeploySuite({
            networks: new string[](0),
            suite: "second-address@0_0_2",
            creationCode: LibLazyBytes.inlined(type(MockDeployableV2).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode),
            storedBytecodeHash: STALE_CODE_HASH,
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployableV2).runtimeCode),
            artifactPath: "test/concrete/MockDeployableV2.sol:MockDeployableV2",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
        return more;
    }
}
