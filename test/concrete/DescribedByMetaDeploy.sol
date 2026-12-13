// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../src/lib/LibLazyBytes.sol";
import {
    DeployDeclaration,
    NetworkDependency,
    DeploySuite,
    DescribedByMetaEmission
} from "../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../lib/LibMockCreate2Mechanism.sol";
import {MockNetworkDeploy} from "../lib/LibMockNetworkRecord.sol";
import {MockDescribedByMeta} from "./MockDescribedByMeta.sol";

contract DescribedByMetaDeploy is ExternalDeployBroadcast {
    address internal sMetaBoard;
    DescribedByMetaEmission[] internal sEmissions;

    //forge-lint: disable-next-line(missing-zero-check)
    function setMetaBoard(address metaBoard) external {
        sMetaBoard = metaBoard;
    }

    function declareEmission(string memory suite, uint256 chainId, uint256 blockNumber) external {
        sEmissions.push(DescribedByMetaEmission({suite: suite, chainId: chainId, blockNumber: blockNumber}));
    }

    function arbitrumAndPolygon() public pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        return networks;
    }

    function externalDescribedSuite(string memory suite, bytes memory meta)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        return LibEncodableDeploySuite.encodable(describedSuite(suite, meta));
    }

    function externalPerNetworkDescribedSuite(string memory suite, bytes memory meta)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        return LibEncodableDeploySuite.encodable(perNetworkDescribedSuite(suite, meta));
    }

    function describedSuite(string memory suite, bytes memory meta) internal pure returns (DeploySuite memory) {
        bytes memory creationCode =
            abi.encodePacked(type(MockDescribedByMeta).creationCode, abi.encode(keccak256(meta)));
        return DeploySuite({
            networks: arbitrumAndPolygon(),
            suite: suite,
            creationCode: LibLazyBytes.inlined(creationCode),
            storedDeployedAddress: LibRainDeploy.zoltuAddress(creationCode),
            storedBytecodeHash: keccak256(type(MockDescribedByMeta).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDescribedByMeta).runtimeCode),
            artifactPath: "test/concrete/MockDescribedByMeta.sol:MockDescribedByMeta",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            describedByMeta: LibLazyBytes.inlined(meta)
        });
    }

    function perNetworkDescribedSuite(string memory suite, bytes memory meta)
        internal
        view
        returns (DeploySuite memory)
    {
        DeploySuite memory described = describedSuite(suite, meta);
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](2);
        networks[0] = LibMockCreate2Mechanism.network(
            MOCK_CREATE2_FACTORY, MOCK_CREATE2_SALT, described.creationCode.get(), 42161, abi.encode(uint256(42161))
        );
        networks[1] = LibMockCreate2Mechanism.network(
            MOCK_CREATE2_FACTORY, MOCK_CREATE2_SALT, described.creationCode.get(), 137, abi.encode(uint256(137))
        );
        described.storedDeployedAddress = address(0);
        described.mechanismData = LibLazyBytes.inlined(
            LibMockCreate2Mechanism.encode(
                MockCreate2Mechanism({
                    factory: MOCK_CREATE2_FACTORY,
                    salt: MOCK_CREATE2_SALT,
                    perNetwork: true,
                    networks: networks,
                    root: ""
                })
            )
        );
        return described;
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        LibMockCreate2Mechanism.extend(d);
        LibRainDeployDeclaration.setNetworks(d, arbitrumAndPolygon());
        DeploySuite[] memory more = new DeploySuite[](1);
        more[0] = describedSuite("described", "");
        LibRainDeployDeclaration.addReleased(d, more);
        d.metaBoard = sMetaBoard;
        d.describedByMetaEmissions = sEmissions;
        return d;
    }
}
