// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IERC5313} from "@openzeppelin-contracts-5.7.0/interfaces/IERC5313.sol";
import {SuiteOwnerUnreadable, SuiteSeatsDeployKey} from "../../../src/abstract/RainDeployBroadcast.sol";
import {DeploySuite, NetworkDependency, UnrecordedOnNetwork} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibMockNetworkRecord, MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_MECHANISM_ID,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism
} from "../../lib/LibMockCreate2Mechanism.sol";
import {IMockMechanismProbe, MOCK_MECHANISM_PROBE} from "../../lib/LibMockMechanismProbe.sol";
import {MockCreate2Deploy} from "../../concrete/MockCreate2Deploy.sol";
import {MockCreate2Factory} from "../../concrete/MockCreate2Factory.sol";
import {MockChainOriginOwned} from "../../concrete/MockChainOriginOwned.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {CallerHeldMockBroadcast} from "../../concrete/CallerHeldMockBroadcast.sol";
import {UnrecordedMockCreate2Deploy} from "../../concrete/UnrecordedMockCreate2Deploy.sol";

/// @title RainDeployBroadcastMockMechanismTest
/// @notice `deployAndBroadcast`, `broadcastSuite` and the seat check over a per-network mechanism.
contract RainDeployBroadcastMockMechanismTest is Test {
    event MockCreate2Verification(string[] networks, string suite, address[] deployed);

    /// PUSH1 0 PUSH1 0 RETURN.
    bytes internal constant NO_RUNTIME_CREATION_CODE = hex"60006000f3";

    MockCreate2Deploy internal sDeploy;
    LocalForkVm internal sForkVm;

    function setUp() external {
        sDeploy = new MockCreate2Deploy();
        sForkVm = new LocalForkVm();
        vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
    }

    function networkAddress(uint256 chainId, bytes memory creationCode) internal pure returns (address) {
        bytes32 salt = keccak256(abi.encode(MOCK_CREATE2_SALT, abi.encode(chainId)));
        return address(
            uint160(
                uint256(keccak256(abi.encodePacked(bytes1(0xff), MOCK_CREATE2_FACTORY, salt, keccak256(creationCode))))
            )
        );
    }

    function networkAddress(uint256 chainId) internal pure returns (address) {
        return networkAddress(chainId, type(MockDeployable).creationCode);
    }

    function names(string memory a, string memory b) internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = a;
        networks[1] = b;
        return networks;
    }

    function arbitrumAndPolygon() internal pure returns (string[] memory) {
        return names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON);
    }

    function arbitrumAndPolygonIds() internal pure returns (uint256[] memory) {
        uint256[] memory chainIds = new uint256[](2);
        chainIds[0] = 42161;
        chainIds[1] = 137;
        return chainIds;
    }

    function anyForkExists() internal returns (bool) {
        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        return forked;
    }

    function testBroadcastsEachNetworkAtItsOwnAddress() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        address[] memory expected = new address[](2);
        expected[0] = networkAddress(42161);
        expected[1] = networkAddress(137);
        string[] memory networks = names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON);
        vm.expectEmit(address(sDeploy));
        emit MockCreate2Verification(networks, release.suite, expected);
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)), networks, 1, LibEncodableDeploySuite.encodable(release)
        );
        assertEq(deployed.length, 2);
        assertEq(deployed[0], expected[0]);
        assertEq(deployed[1], expected[1]);
        assertEq(expected[0].code, type(MockDeployable).runtimeCode);
        assertEq(expected[1].code, type(MockDeployable).runtimeCode);
    }

    /// The mechanism's verification log replaces the Zoltu verify commands.
    function testBroadcastFormatsNoZoltuVerifyCommand() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectCall(address(sForkVm), abi.encodeWithSignature("toString(address)", networkAddress(42161)), 0);
        sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(release)
        );
    }

    /// A network the release lists but records nothing on is refused before any fork.
    function testBroadcastRefusesAListedNetworkTheReleaseRecordsNothingOnBeforeAnyFork() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(release);
        MockNetworkDeploy[] memory first = new MockNetworkDeploy[](1);
        first[0] = mechanism.networks[0];
        mechanism.networks = first;
        release.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        vm.expectRevert(abi.encodeWithSelector(UnrecordedOnNetwork.selector, release.suite, uint256(137)));
        sDeploy.externalDeployAndBroadcast(
            vm, names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON), 1, LibEncodableDeploySuite.encodable(release)
        );
        assertFalse(anyForkExists());
    }

    function testNetworkDeploysRefusesANetworkTheMechanismRecordsNothingOn() external {
        UnrecordedMockCreate2Deploy deploy = new UnrecordedMockCreate2Deploy();
        DeploySuite memory release = LibEncodableDeploySuite.lazy(deploy.externalMockRelease());
        vm.expectRevert(abi.encodeWithSelector(UnrecordedOnNetwork.selector, release.suite, uint256(42161)));
        deploy.externalNetworkDeploys(
            LibEncodableDeploySuite.encodable(release), names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON)
        );
    }

    /// A network the mechanism's own records add broadcasts at its recorded address.
    function testBroadcastsARecordedNetwork() external {
        string memory root = "test/generated-snapshot/broadcast-mock-recorded";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        try vm.removeDir(root, true) {} catch {}
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] =
            MockNetworkDeploy({chainId: 8453, data: abi.encode(uint256(8453)), deployedAddress: networkAddress(8453)});
        sDeploy.setMockRecordRoot(root);
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        LibMockNetworkRecord.write(vm, root, release.suite, recorded);
        DeploySuite memory frozen = LibEncodableDeploySuite.lazy(
            sDeploy.externalAddRecordedNetworks(LibEncodableDeploySuite.encodable(release))
        );
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.BASE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(frozen)
        );
        assertEq(deployed[0], networkAddress(8453));
        assertEq(deployed[1], networkAddress(137));
        assertEq(networkAddress(8453).code, type(MockDeployable).runtimeCode);
    }

    /// The recorded address on each network is held to the mechanism's derivation there before any fork.
    function testBroadcastRefusesAStaleRecordedAddressBeforeAnyFork() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(release);
        mechanism.networks[1].deployedAddress = address(0x5a1e);
        release.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedDeployedAddress.selector, address(0x5a1e), networkAddress(137)
            )
        );
        sDeploy.externalDeployAndBroadcast(
            vm, names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON), 1, LibEncodableDeploySuite.encodable(release)
        );
        assertFalse(anyForkExists());
    }

    /// The one call is the declaration's `addReleased`; `broadcastSuite` adds no records of its own.
    function testBroadcastSuiteAddsNoRecordedNetworksBeyondTheDeclarations() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(IMockMechanismProbe.addRecordedNetworks, (MOCK_CREATE2_MECHANISM_ID, release.suite)),
            1
        );
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(release), new string[](0), 1
        );
    }

    /// The declared networks widen copies; the declared release, its records added, and the declaration are what
    /// they were.
    function testBroadcastSuiteLeavesTheCallersSuiteUnchanged() external {
        string memory root = "test/generated-snapshot/broadcast-mock-caller-held";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        try vm.removeDir(root, true) {} catch {}
        CallerHeldMockBroadcast deploy = new CallerHeldMockBroadcast();
        deploy.setMockRecordRoot(root);
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] =
            MockNetworkDeploy({chainId: 56, data: abi.encode(uint256(56)), deployedAddress: networkAddress(56)});
        LibMockNetworkRecord.write(vm, root, deploy.externalMockRelease().suite, recorded);
        assertEq(deploy.externalReleased()[0].networks.length, 3);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        (bytes32 suiteBefore, bytes32 suiteAfter, bytes32 declarationBefore, bytes32 declarationAfter) =
            deploy.broadcastRelease(Vm(address(sForkVm)), networks, 0xa11ce);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
        assertEq(suiteAfter, suiteBefore);
        assertEq(declarationAfter, declarationBefore);
        assertEq(networkAddress(42161).code, type(MockDeployable).runtimeCode);
    }

    function originOwnedOnSuite(uint256 ownedOn) internal view returns (DeploySuite memory) {
        return arbitrumAndPolygonSuite(abi.encodePacked(type(MockChainOriginOwned).creationCode, abi.encode(ownedOn)));
    }

    function arbitrumAndPolygonSuite(bytes memory creationCode) internal view returns (DeploySuite memory) {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](2);
        networks[0] = MockNetworkDeploy({
            chainId: 42161, data: abi.encode(uint256(42161)), deployedAddress: networkAddress(42161, creationCode)
        });
        networks[1] = MockNetworkDeploy({
            chainId: 137, data: abi.encode(uint256(137)), deployedAddress: networkAddress(137, creationCode)
        });
        DeploySuite memory suite = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        suite.creationCode = LibLazyBytes.inlined(creationCode);
        suite.dependencies = LibLazyBytes.inlined(new NetworkDependency[](0));
        suite.networks = LibMockCreate2Mechanism.networkNames(networks);
        suite.mechanismData = LibLazyBytes.inlined(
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
        return suite;
    }

    /// The seat check deploys each network's address under its own chain id: the one seating the deploy key there
    /// refuses the broadcast, by its own address.
    function testSeatCheckDeploysEachNetworkUnderItsOwnChainId() external {
        address deployer = vm.addr(1);
        DeploySuite memory suite = originOwnedOnSuite(137);
        vm.expectRevert(
            abi.encodeWithSelector(
                SuiteSeatsDeployKey.selector, suite.suite, networkAddress(137, suite.creationCode.get())
            )
        );
        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrumAndPolygon(), deployer
        );
    }

    /// The codeless address answers `owner()` with a whole word naming someone else, so only its missing code refuses
    /// it.
    function testBroadcastRefusesADeployStepLeavingNoCodeAsUnreadable() external {
        DeploySuite memory suite = arbitrumAndPolygonSuite(NO_RUNTIME_CREATION_CODE);
        suite.suite = "no-code@0_0_1";
        address deployed = networkAddress(42161, suite.creationCode.get());
        vm.mockCall(deployed, abi.encodeCall(IERC5313.owner, ()), abi.encode(address(0xB0B)));
        bytes memory refusal =
            abi.encodeWithSelector(SuiteOwnerUnreadable.selector, suite.suite, deployed, uint256(42161));
        vm.expectRevert(refusal);
        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrumAndPolygon(), vm.addr(1)
        );
        vm.expectRevert(refusal);
        sDeploy.externalDeclareAndBroadcastSuite(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), new string[](0), 1
        );
    }

    function testSeatCheckLeavesNothingDeployed() external {
        DeploySuite memory suite = originOwnedOnSuite(1);
        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrumAndPolygon(), vm.addr(1)
        );
        assertEq(networkAddress(42161, suite.creationCode.get()).code.length, 0);
        assertEq(networkAddress(137, suite.creationCode.get()).code.length, 0);
    }

    function testSeatCheckDeploysOnlyTheChainsOwnNetworkPerChain() external {
        DeploySuite memory suite = originOwnedOnSuite(1);
        vm.expectCall(MOCK_CREATE2_FACTORY, abi.encodeWithSelector(MockCreate2Factory.deploy.selector), 2);
        sDeploy.externalCheckSeatsNoDeployKey(
            Vm(address(sForkVm)), LibEncodableDeploySuite.encodable(suite), arbitrumAndPolygon(), vm.addr(1)
        );
    }

    /// The broadcast runs the mechanism's `checkOnChain` once on each target's fork, at the suite's address there.
    function testBroadcastChecksOnChainOncePerNetworkAtItsAddress() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkOnChain,
                (MOCK_CREATE2_MECHANISM_ID, release.suite, LibRainDeploy.ARBITRUM_ONE, 42161, networkAddress(42161))
            ),
            1
        );
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkOnChain,
                (MOCK_CREATE2_MECHANISM_ID, release.suite, LibRainDeploy.POLYGON, 137, networkAddress(137))
            ),
            1
        );
        sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(release)
        );
    }

    /// The broadcast runs the mechanism's `checkNetwork` once on each target's fork, with that fork selected, and
    /// `checkNetworks` once over every target before any fork.
    function testBroadcastChecksEachNetworkOnItsOwnFork() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkNetwork, (MOCK_CREATE2_MECHANISM_ID, LibRainDeploy.ARBITRUM_ONE, 42161, 42161)
            ),
            1
        );
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkNetwork, (MOCK_CREATE2_MECHANISM_ID, LibRainDeploy.POLYGON, 137, 137)
            ),
            1
        );
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(IMockMechanismProbe.checkNetworks, (MOCK_CREATE2_MECHANISM_ID, arbitrumAndPolygonIds())),
            1
        );
        sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(release)
        );
    }

    /// A `checkOnChain` refusal on the second network aborts the broadcast before its step: nothing lands there.
    function testBroadcastOnChainRefusalStopsBeforeTheStep() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.mockCallRevert(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkOnChain,
                (MOCK_CREATE2_MECHANISM_ID, release.suite, LibRainDeploy.POLYGON, 137, networkAddress(137))
            ),
            abi.encode("refused")
        );
        vm.expectRevert(abi.encode("refused"));
        sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(release)
        );
        assertEq(networkAddress(137).code.length, 0);
    }

    /// A `checkNetworks` refusal aborts the broadcast before any fork.
    function testBroadcastCheckNetworksRefusalStopsBeforeAnyFork() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.mockCallRevert(
            MOCK_MECHANISM_PROBE,
            abi.encodeWithSelector(IMockMechanismProbe.checkNetworks.selector),
            abi.encode("refused")
        );
        vm.expectRevert(abi.encode("refused"));
        sDeploy.externalDeployAndBroadcast(
            Vm(address(sForkVm)),
            names(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            1,
            LibEncodableDeploySuite.encodable(release)
        );
        assertFalse(anyForkExists());
    }
}
