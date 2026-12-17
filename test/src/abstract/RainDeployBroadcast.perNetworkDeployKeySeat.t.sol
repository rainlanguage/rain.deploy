// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {NetworkDependency, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {SuiteSeatsDeployKey} from "../../../src/abstract/RainDeployBroadcast.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../../lib/LibMockCreate2Mechanism.sol";
import {MockBoundOwner} from "../../concrete/MockBoundOwner.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {OWNER_BOUND_SUITE, PerNetworkOwnerDeploy} from "../../concrete/PerNetworkOwnerDeploy.sol";

/// @title RainDeployBroadcastPerNetworkDeployKeySeatTest
/// @notice A consumer whose per-network deploy step data seats the deploy key on one network is refused, though the
/// suite's own creation code seats it nowhere.
contract RainDeployBroadcastPerNetworkDeployKeySeatTest is Test {
    address constant OTHER_OWNER = address(0xB0B);
    uint256 constant DEPLOYER_KEY = 1;

    PerNetworkOwnerDeploy internal sDeploy;
    LocalForkVm internal sForkVm;

    function setUp() external {
        sDeploy = new PerNetworkOwnerDeploy();
        sForkVm = new LocalForkVm();
    }

    function chainIds() internal pure returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 42161;
        ids[1] = 137;
        return ids;
    }

    function networks() internal pure returns (string[] memory) {
        string[] memory names = new string[](2);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        return names;
    }

    function boundCreationCode(address owner) internal pure returns (bytes memory) {
        return abi.encodePacked(type(MockBoundOwner).creationCode, abi.encode(owner));
    }

    /// Where `MockBoundOwner` bound to `owner` lands at `chainId`'s salt.
    function boundAddress(uint256 chainId, address owner) internal pure returns (address) {
        return LibMockCreate2Mechanism.create2Address(
            MOCK_CREATE2_FACTORY,
            keccak256(abi.encode(MOCK_CREATE2_SALT, abi.encode(chainId))),
            boundCreationCode(owner)
        );
    }

    /// Sets each network's owner on the deploy and returns `OWNER_BOUND_SUITE` recording where each network's data
    /// lands. Its own creation code is bound to `OTHER_OWNER`, so deploying it seats the deploy key nowhere.
    function ownerBoundSuite(address[] memory owners) internal returns (DeploySuite memory) {
        uint256[] memory ids = chainIds();
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            sDeploy.setOwner(ids[i], owners[i]);
            recorded[i] = MockNetworkDeploy({
                chainId: ids[i], data: abi.encode(ids[i]), deployedAddress: boundAddress(ids[i], owners[i])
            });
        }
        return DeploySuite({
            networks: LibMockCreate2Mechanism.networkNames(recorded),
            suite: OWNER_BOUND_SUITE,
            creationCode: LibLazyBytes.inlined(boundCreationCode(OTHER_OWNER)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(type(MockBoundOwner).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockBoundOwner).runtimeCode),
            artifactPath: "test/concrete/MockBoundOwner.sol:MockBoundOwner",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(
                LibMockCreate2Mechanism.encode(
                    MockCreate2Mechanism({
                        factory: MOCK_CREATE2_FACTORY,
                        salt: MOCK_CREATE2_SALT,
                        perNetwork: true,
                        networks: recorded,
                        root: ""
                    })
                )
            ),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// The owners with the deploy key on network `seated` and `OTHER_OWNER` elsewhere.
    function ownersSeating(uint256 seated) internal pure returns (address[] memory) {
        address[] memory owners = new address[](2);
        owners[0] = OTHER_OWNER;
        owners[1] = OTHER_OWNER;
        owners[seated] = vm.addr(DEPLOYER_KEY);
        return owners;
    }

    /// The seat check refuses the network whose own data seats the deploy key, naming that network's address.
    /// @param seated The network seating the deploy key.
    function testSeatCheckRefusesANetworkWhoseOwnDataSeatsTheDeployKey(uint256 seated) external {
        seated = bound(seated, 0, 1);
        address deployer = vm.addr(DEPLOYER_KEY);
        DeploySuite memory suite = ownerBoundSuite(ownersSeating(seated));

        vm.expectRevert(
            abi.encodeWithSelector(
                SuiteSeatsDeployKey.selector, OWNER_BOUND_SUITE, boundAddress(chainIds()[seated], deployer)
            )
        );
        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), networks(), deployer
        );
    }

    /// The broadcast refuses before broadcasting to any network when one network's own data seats the deploy key.
    /// @param seated The network seating the deploy key.
    function testBroadcastRefusesANetworkWhoseOwnDataSeatsTheDeployKey(uint256 seated) external {
        seated = bound(seated, 0, 1);
        DeploySuite memory suite = ownerBoundSuite(ownersSeating(seated));

        vm.expectRevert(
            abi.encodeWithSelector(
                SuiteSeatsDeployKey.selector, OWNER_BOUND_SUITE, boundAddress(chainIds()[seated], vm.addr(DEPLOYER_KEY))
            )
        );
        sDeploy.externalDeclareAndBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), networks(), DEPLOYER_KEY
        );
    }

    /// No network's own data seating the deploy key passes the seat check.
    /// @param owner The owner another network's data seats.
    function testSeatCheckPassesWhenNoNetworksOwnDataSeatsTheDeployKey(address owner) external {
        address deployer = vm.addr(DEPLOYER_KEY);
        vm.assume(owner != deployer);
        address[] memory owners = new address[](2);
        owners[0] = OTHER_OWNER;
        owners[1] = owner;

        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(ownerBoundSuite(owners)), networks(), deployer
        );
    }
}
