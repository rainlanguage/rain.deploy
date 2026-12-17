// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployDeclarationChecks} from "../../src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeploy, NetworkDependency} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockDeployable} from "../concrete/MockDeployable.sol";
import {
    MOCK_DEPLOYABLE_ADDRESS,
    MOCK_EXTERNAL_ADDRESS,
    MockReachingDeployable
} from "../concrete/MockReachingDeployable.sol";

bytes constant MOCK_EXTERNAL_RUNTIME_CODE = hex"00c0ffee";

enum DeclarationDefect {
    None,
    ZeroDependency,
    RepeatedDependency,
    AdjacentRepeatedDependency,
    UndeclaredSibling,
    UndeclaredExternal,
    OverDeclaredDependency,
    UnknownDependency,
    SiblingRuntimeCode,
    ExternalRuntimeCode,
    DisjointNetworksRepeatedDependency,
    OverlappingNetworksRepeatedDependency
}

/// @title ReachingDeploySuites
/// @notice A declaration whose suites embed a sibling and an external deployment
/// with a leading zero byte, with one `DeclarationDefect` applied to
/// `reachingDeclared()`.
abstract contract ReachingDeploySuites is RainDeployDeclarationChecks {
    DeclarationDefect internal sDefect;
    string internal sWorkflow = "test/fixture-dispatch/dispatchable.yaml";

    function onEveryNetwork(DeployDependency[] memory deps) internal pure returns (NetworkDependency[] memory) {
        return LibRainDeploy.onNetworks(deps, LibRainDeploy.supportedNetworks());
    }

    function leafSuite(string memory key) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: key,
            creationCode: LibLazyBytes.inlined(type(MockDeployable).creationCode),
            storedDeployedAddress: MOCK_DEPLOYABLE_ADDRESS,
            storedBytecodeHash: keccak256(type(MockDeployable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode),
            artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function reachingDependencies() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](2);
        deps[0] = DeployDependency({
            deployedAddress: MOCK_DEPLOYABLE_ADDRESS, codeHash: keccak256(type(MockDeployable).runtimeCode)
        });
        deps[1] =
            DeployDependency({deployedAddress: MOCK_EXTERNAL_ADDRESS, codeHash: keccak256(MOCK_EXTERNAL_RUNTIME_CODE)});
        return deps;
    }

    function reachingSuite(string memory key) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            networks: new string[](0),
            suite: key,
            creationCode: LibLazyBytes.inlined(type(MockReachingDeployable).creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(type(MockReachingDeployable).creationCode),
            storedBytecodeHash: keccak256(type(MockReachingDeployable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockReachingDeployable).runtimeCode),
            artifactPath: "test/concrete/MockReachingDeployable.sol:MockReachingDeployable",
            dependencies: LibLazyBytes.inlined(onEveryNetwork(reachingDependencies())),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function reachingReleased() internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = leafSuite("mock-deployable@0_0_1");
        return suites;
    }

    function reachingDeclared() internal view returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = new DeploySuite[](2);
        suites[0] = leafSuite("mock-deployable");
        suites[1] = reachingSuite("mock-reaching-deployable");

        DeploySuite memory leaf = suites[0];
        DeploySuite memory reaching = suites[1];
        DeployDependency[] memory reached = reachingDependencies();
        DeclarationDefect defect = sDefect;
        if (defect == DeclarationDefect.ZeroDependency) {
            leaf.dependencies = LibLazyBytes.inlined(onEveryNetwork(new DeployDependency[](1)));
        } else if (defect == DeclarationDefect.RepeatedDependency) {
            DeployDependency[] memory deps = new DeployDependency[](3);
            deps[0] = reached[0];
            deps[1] = reached[1];
            deps[2] = reached[0];
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.AdjacentRepeatedDependency) {
            DeployDependency[] memory deps = new DeployDependency[](3);
            deps[0] = reached[0];
            deps[1] = reached[1];
            deps[2] = reached[1];
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.UndeclaredSibling) {
            DeployDependency[] memory deps = new DeployDependency[](1);
            deps[0] = reached[1];
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.UndeclaredExternal) {
            DeployDependency[] memory deps = new DeployDependency[](1);
            deps[0] = reached[0];
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.OverDeclaredDependency) {
            DeployDependency[] memory deps = new DeployDependency[](1);
            deps[0] = DeployDependency({
                deployedAddress: reaching.storedDeployedAddress, codeHash: keccak256(reaching.storedRuntimeCode.get())
            });
            leaf.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.UnknownDependency) {
            DeployDependency[] memory deps = new DeployDependency[](1);
            deps[0] = DeployDependency({deployedAddress: address(0xdead), codeHash: keccak256("")});
            leaf.dependencies = LibLazyBytes.inlined(onEveryNetwork(deps));
        } else if (defect == DeclarationDefect.SiblingRuntimeCode) {
            reached[0].codeHash = keccak256(type(MockReachingDeployable).runtimeCode);
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(reached));
        } else if (defect == DeclarationDefect.ExternalRuntimeCode) {
            reached[1].codeHash = keccak256(hex"00");
            reaching.dependencies = LibLazyBytes.inlined(onEveryNetwork(reached));
        } else if (defect == DeclarationDefect.DisjointNetworksRepeatedDependency) {
            reaching.dependencies =
                LibLazyBytes.inlined(splitAcross(reached, pair(LibRainDeploy.POLYGON, LibRainDeploy.FLARE)));
        } else if (defect == DeclarationDefect.OverlappingNetworksRepeatedDependency) {
            reaching.dependencies =
                LibLazyBytes.inlined(splitAcross(reached, pair(LibRainDeploy.POLYGON, LibRainDeploy.BASE)));
        }
        return suites;
    }

    function pair(string memory a, string memory b) internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = a;
        networks[1] = b;
        return networks;
    }

    /// `reached[0]` on Arbitrum and Base, `reached[1]` everywhere, then `reached[0]` with other code on `second`.
    function splitAcross(DeployDependency[] memory reached, string[] memory second)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        NetworkDependency[] memory deps = new NetworkDependency[](3);
        deps[0] = NetworkDependency(pair(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE), reached[0]);
        deps[1] = NetworkDependency(LibRainDeploy.supportedNetworks(), reached[1]);
        deps[2] = NetworkDependency(
            second, DeployDependency({deployedAddress: reached[0].deployedAddress, codeHash: keccak256(hex"00")})
        );
        return deps;
    }

    function reachingExternalDeployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory externals = new ExternalDeployment[](1);
        externals[0] = ExternalDeployment({
            deployedAddress: MOCK_EXTERNAL_ADDRESS,
            codeHash: keccak256(MOCK_EXTERNAL_RUNTIME_CODE),
            runtimeCode: LibLazyBytes.inlined(MOCK_EXTERNAL_RUNTIME_CODE)
        });
        return externals;
    }

    /// Sets `d`'s external deployments and dispatch workflow to this fixture's.
    /// @param d The declaration, mutated.
    function extendReaching(DeployDeclaration memory d) internal view {
        d.externalDeployments = reachingExternalDeployments();
        d.dispatchWorkflow = sWorkflow;
    }
}
