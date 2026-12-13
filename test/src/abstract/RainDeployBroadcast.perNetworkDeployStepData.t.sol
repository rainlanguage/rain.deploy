// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {NetworkDependency, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, NetworkDeploys} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../../lib/LibMockCreate2Mechanism.sol";
import {ExampleDeploy} from "../../concrete/ExampleDeploy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockBeaconBound} from "../../concrete/MockBeaconBound.sol";
import {MockCreate2Deploy} from "../../concrete/MockCreate2Deploy.sol";
import {MockCreate2Factory} from "../../concrete/MockCreate2Factory.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {BEACON_BOUND_SUITE, PerNetworkBeaconDeploy} from "../../concrete/PerNetworkBeaconDeploy.sol";

/// @title RainDeployBroadcastPerNetworkDeployStepDataTest
/// @notice A consumer overriding `deployStepData` and `deployedAddress` with each network's own data, broadcast to
/// Arbitrum One, Polygon and Base in one run; consumers that do not override.
contract RainDeployBroadcastPerNetworkDeployStepDataTest is Test {
    event MockCreate2Verification(string[] networks, string suite, address[] deployed);

    PerNetworkBeaconDeploy internal sDeploy;
    LocalForkVm internal sForkVm;

    function setUp() external {
        sDeploy = new PerNetworkBeaconDeploy();
        sForkVm = new LocalForkVm();
        vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
        uint256[] memory ids = chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            sDeploy.setBeacon(ids[i], beacon(ids[i]));
        }
    }

    function chainIds() internal pure returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](3);
        ids[0] = 42161;
        ids[1] = 137;
        ids[2] = 8453;
        return ids;
    }

    function networks() internal pure returns (string[] memory) {
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        names[2] = LibRainDeploy.BASE;
        return names;
    }

    function beacon(uint256 chainId) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encode("beacon", chainId)))));
    }

    function salt(uint256 chainId) internal pure returns (bytes32) {
        return keccak256(abi.encode(MOCK_CREATE2_SALT, abi.encode(chainId)));
    }

    function create2Address(bytes32 create2Salt, bytes memory creationCode) internal pure returns (address) {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(bytes1(0xff), MOCK_CREATE2_FACTORY, create2Salt, keccak256(creationCode))
                    )
                )
            )
        );
    }

    function boundCreationCode(address bound) internal pure returns (bytes memory) {
        return abi.encodePacked(type(MockBeaconBound).creationCode, abi.encode(bound));
    }

    /// Where `MockBeaconBound` bound to each network's beacon lands at that network's salt.
    function boundAddresses() internal pure returns (address[] memory) {
        uint256[] memory ids = chainIds();
        address[] memory addresses = new address[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            addresses[i] = create2Address(salt(ids[i]), boundCreationCode(beacon(ids[i])));
        }
        return addresses;
    }

    /// `BEACON_BOUND_SUITE` on every network of `chainIds()`, recording `recorded` there.
    function beaconBoundSuite(address[] memory recorded) internal pure returns (DeploySuite memory) {
        uint256[] memory ids = chainIds();
        MockNetworkDeploy[] memory recordedNetworks = new MockNetworkDeploy[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            recordedNetworks[i] =
                MockNetworkDeploy({chainId: ids[i], data: abi.encode(ids[i]), deployedAddress: recorded[i]});
        }
        return DeploySuite({
            suite: BEACON_BOUND_SUITE,
            creationCode: LibLazyBytes.inlined(type(MockBeaconBound).creationCode),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(type(MockBeaconBound).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockBeaconBound).runtimeCode),
            artifactPath: "test/concrete/MockBeaconBound.sol:MockBeaconBound",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(
                LibMockCreate2Mechanism.encode(
                    MockCreate2Mechanism({
                        factory: MOCK_CREATE2_FACTORY,
                        salt: MOCK_CREATE2_SALT,
                        perNetwork: true,
                        networks: recordedNetworks,
                        root: ""
                    })
                )
            ),
            networks: LibMockCreate2Mechanism.networkNames(recordedNetworks),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function anyForkExists() internal returns (bool) {
        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        return forked;
    }

    /// Each network's step data is the creation code bound to that network's beacon at its salt, derived and recorded
    /// at that network's own address.
    function testNetworkDeploysCarryEachNetworksOwnDataAndAddress() external view {
        address[] memory expected = boundAddresses();
        NetworkDeploys memory deploys =
            sDeploy.externalNetworkDeploys(LibEncodableDeploySuite.encodable(beaconBoundSuite(expected)), networks());
        uint256[] memory ids = chainIds();
        assertEq(deploys.deployStepData.length, ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            assertEq(
                deploys.deployStepData[i],
                abi.encode(MOCK_CREATE2_FACTORY, salt(ids[i]), boundCreationCode(beacon(ids[i])))
            );
            assertEq(deploys.derivedAddresses[i], expected[i]);
            assertEq(deploys.expectedAddresses[i], expected[i]);
        }
    }

    /// One run deploys each network's own data once, landing at that network's own address holding that network's
    /// beacon.
    function testOneRunDeploysEachNetworksOwnDataAtItsOwnAddress() external {
        address[] memory expected = boundAddresses();
        DeploySuite memory suite = beaconBoundSuite(expected);
        uint256[] memory ids = chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            vm.expectCall(
                MOCK_CREATE2_FACTORY,
                abi.encodeCall(MockCreate2Factory.deploy, (salt(ids[i]), boundCreationCode(beacon(ids[i])))),
                1
            );
        }
        vm.expectEmit(address(sDeploy));
        emit MockCreate2Verification(networks(), suite.suite, expected);
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)), networks(), 1, LibEncodableDeploySuite.encodable(suite)
        );
        assertEq(deployed.length, ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            assertEq(deployed[i], expected[i]);
            assertEq(expected[i].code, type(MockBeaconBound).runtimeCode);
            assertEq(MockBeaconBound(expected[i]).sBeacon(), beacon(ids[i]));
        }
    }

    /// A network whose data no longer derives its recorded address is refused naming both, before any fork.
    /// @param index The network whose beacon moves.
    /// @param moved The beacon it moves to.
    function testRefusesANetworkWhoseDataDerivesOffItsRecordedAddress(uint256 index, address moved) external {
        uint256[] memory ids = chainIds();
        index = bound(index, 0, ids.length - 1);
        vm.assume(moved != beacon(ids[index]));
        address[] memory recorded = boundAddresses();
        DeploySuite memory suite = beaconBoundSuite(recorded);
        sDeploy.setBeacon(ids[index], moved);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedDeployedAddress.selector,
                recorded[index],
                create2Address(salt(ids[index]), boundCreationCode(moved))
            )
        );
        sDeploy.externalDeployAndBroadcast(vm, networks(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    /// A Zoltu consumer that overrides neither hook gets the creation code and its one Zoltu address on every network.
    function testNonOverridingZoltuConsumerKeepsOneCreationCodeAndAddressEverywhere() external {
        ExampleDeploy deploy = new ExampleDeploy();
        address zoltu = LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode);
        DeploySuite memory suite = DeploySuite({
            suite: "zoltu",
            creationCode: LibLazyBytes.inlined(type(MockDeployable).creationCode),
            storedDeployedAddress: zoltu,
            storedBytecodeHash: keccak256(type(MockDeployable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockDeployable).runtimeCode),
            artifactPath: "test/concrete/MockDeployable.sol:MockDeployable",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            networks: new string[](0),
            describedByMeta: LibLazyBytes.empty()
        });
        NetworkDeploys memory deploys =
            deploy.externalNetworkDeploys(LibEncodableDeploySuite.encodable(suite), networks());
        assertEq(deploys.deployStepData.length, chainIds().length);
        for (uint256 i = 0; i < deploys.deployStepData.length; i++) {
            assertEq(deploys.deployStepData[i], type(MockDeployable).creationCode);
            assertEq(deploys.derivedAddresses[i], zoltu);
            assertEq(deploys.expectedAddresses[i], zoltu);
        }
    }

    /// A per-network consumer that overrides neither hook gets its mechanism's data and address on each network.
    function testNonOverridingPerNetworkConsumerKeepsTheMechanismsDataOnEachNetwork() external {
        MockCreate2Deploy deploy = new MockCreate2Deploy();
        string[] memory names = new string[](2);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        uint256[2] memory ids = [uint256(42161), 137];
        NetworkDeploys memory deploys = deploy.externalNetworkDeploys(deploy.externalMockRelease(), names);
        assertEq(deploys.deployStepData.length, ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            address expected = create2Address(salt(ids[i]), type(MockDeployable).creationCode);
            assertEq(
                deploys.deployStepData[i],
                abi.encode(MOCK_CREATE2_FACTORY, salt(ids[i]), type(MockDeployable).creationCode)
            );
            assertEq(deploys.derivedAddresses[i], expected);
            assertEq(deploys.expectedAddresses[i], expected);
        }
    }
}
